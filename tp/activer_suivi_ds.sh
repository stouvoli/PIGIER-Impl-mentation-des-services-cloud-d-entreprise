#!/usr/bin/env bash
set -euo pipefail

read -r -p "Entrez votre matricule (lettres et chiffres uniquement) : " RAW_MATRICULE
MATRICULE=$(echo "$RAW_MATRICULE" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-30)

if [ -z "$MATRICULE" ]; then
  echo "Erreur : matricule invalide."
  exit 1
fi

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION="${AWS_REGION:-$(aws configure get region || true)}"
REGION="${REGION:-us-east-1}"

TRAIL_NAME="trail-ds-${MATRICULE}"
BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"

echo "Initialisation du suivi sur le compte ${ACCOUNT_ID} (région : ${REGION})..."

# 1. Création et verrouillage du compartiment S3 de journaux
aws s3 mb "s3://${BUCKET_NAME}" --region "${REGION}"

aws s3api put-public-access-block \
  --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# 2. Stratégie S3 autorisant uniquement ce trail CloudTrail à écrire dans le compartiment
cat << POLICY > /tmp/ct-bucket-policy.json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AWSCloudTrailAclCheck",
      "Effect": "Allow",
      "Principal": { "Service": "cloudtrail.amazonaws.com" },
      "Action": "s3:GetBucketAcl",
      "Resource": "arn:aws:s3:::${BUCKET_NAME}",
      "Condition": {
        "StringEquals": {
          "aws:SourceArn": "arn:aws:cloudtrail:${REGION}:${ACCOUNT_ID}:trail/${TRAIL_NAME}"
        }
      }
    },
    {
      "Sid": "AWSCloudTrailWrite",
      "Effect": "Allow",
      "Principal": { "Service": "cloudtrail.amazonaws.com" },
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::${BUCKET_NAME}/AWSLogs/${ACCOUNT_ID}/*",
      "Condition": {
        "StringEquals": {
          "s3:x-amz-acl": "bucket-owner-full-control",
          "aws:SourceArn": "arn:aws:cloudtrail:${REGION}:${ACCOUNT_ID}:trail/${TRAIL_NAME}"
        }
      }
    }
  ]
}
POLICY

aws s3api put-bucket-policy \
  --bucket "${BUCKET_NAME}" \
  --policy file:///tmp/ct-bucket-policy.json

# 3. Création du journal multirégional avec validation cryptographique
aws cloudtrail create-trail \
  --name "${TRAIL_NAME}" \
  --s3-bucket-name "${BUCKET_NAME}" \
  --is-multi-region-trail \
  --include-global-service-events \
  --enable-log-file-validation \
  --region "${REGION}" >/dev/null

# 4. Sélecteurs avancés : gestion (toutes régions) + données S3 (hors bucket logs), Lambda, DynamoDB
cat << SELECTORS > /tmp/ct-selectors.json
[
  {
    "Name": "Evenements de gestion",
    "FieldSelectors": [
      { "Field": "eventCategory", "Equals": ["Management"] }
    ]
  },
  {
    "Name": "Evenements de donnees S3 hors logs",
    "FieldSelectors": [
      { "Field": "eventCategory", "Equals": ["Data"] },
      { "Field": "resources.type", "Equals": ["AWS::S3::Object"] },
      { "Field": "resources.ARN", "NotStartsWith": ["arn:aws:s3:::${BUCKET_NAME}/"] }
    ]
  },
  {
    "Name": "Invocations AWS Lambda",
    "FieldSelectors": [
      { "Field": "eventCategory", "Equals": ["Data"] },
      { "Field": "resources.type", "Equals": ["AWS::Lambda::Function"] }
    ]
  },
  {
    "Name": "Evenements de donnees DynamoDB",
    "FieldSelectors": [
      { "Field": "eventCategory", "Equals": ["Data"] },
      { "Field": "resources.type", "Equals": ["AWS::DynamoDB::Table"] }
    ]
  }
]
SELECTORS

aws cloudtrail put-event-selectors \
  --trail-name "${TRAIL_NAME}" \
  --advanced-event-selectors file:///tmp/ct-selectors.json \
  --region "${REGION}" >/dev/null

# 5. Démarrage de l'enregistrement et sauvegarde du contexte dans CloudShell
aws cloudtrail start-logging --name "${TRAIL_NAME}" --region "${REGION}"

cat << ENV > ~/.ds_cloudtrail.env
MATRICULE="${MATRICULE}"
ACCOUNT_ID="${ACCOUNT_ID}"
REGION="${REGION}"
TRAIL_NAME="${TRAIL_NAME}"
BUCKET_NAME="${BUCKET_NAME}"
ENV

rm -f /tmp/ct-bucket-policy.json /tmp/ct-selectors.json

echo "============================================================"
echo "Suivi CloudTrail activé."
echo "Trail  : ${TRAIL_NAME}"
echo "Bucket : ${BUCKET_NAME}"
echo "Région : ${REGION}"
aws cloudtrail get-trail-status \
  --name "${TRAIL_NAME}" \
  --region "${REGION}" \
  --query '{IsLogging:IsLogging,StartLoggingTime:StartLoggingTime}'
echo "============================================================"

