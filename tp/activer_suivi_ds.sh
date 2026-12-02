#!/usr/bin/env bash
set -euo pipefail

TAG_KEY="Devoir"
TAG_VALUE="${2:-DS-Ch1-5}"

# Récupération du matricule (argument 1 ou saisie interactive)
MATRICULE="${1:-}"
if [[ -z "$MATRICULE" ]]; then
  read -rp "Entrez votre matricule étudiant (8 chiffres) : " MATRICULE
fi
MATRICULE="$(echo "$MATRICULE" | tr -d '[:space:]')"

if [[ -z "$MATRICULE" ]]; then
  echo "Erreur : le matricule ne peut pas être vide." >&2
  exit 1
fi

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGION="${AWS_REGION:-$(aws configure get region)}"

if [[ -z "$REGION" ]]; then
  echo "Erreur : impossible de déterminer la région AWS active." >&2
  exit 1
fi

BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"
TRAIL_NAME="trail-ds-${MATRICULE}"
ENV_FILE="${HOME}/.ds_cloudtrail.env"

echo "=== Initialisation du suivi CloudTrail ==="
echo "Compte   : ${ACCOUNT_ID}"
echo "Région   : ${REGION}"
echo "Bucket   : ${BUCKET_NAME}"
echo "Trail    : ${TRAIL_NAME}"
echo "Balise   : ${TAG_KEY}=${TAG_VALUE}"

# 1. Création du compartiment S3 dans la région active (si inexistant)
if ! aws s3api head-bucket --bucket "$BUCKET_NAME" 2>/dev/null; then
  if [[ "$REGION" == "us-east-1" ]]; then
    aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$REGION" >/dev/null
  else
    aws s3api create-bucket \
      --bucket "$BUCKET_NAME" \
      --region "$REGION" \
      --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
  fi
fi

# 2. Blocage de l'accès public S3
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

# 3. Politique S3 autorisant l'écriture par CloudTrail
POLICY_JSON=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AWSCloudTrailAclCheck",
      "Effect": "Allow",
      "Principal": {"Service": "cloudtrail.amazonaws.com"},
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
      "Principal": {"Service": "cloudtrail.amazonaws.com"},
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
EOF
)
aws s3api put-bucket-policy --bucket "$BUCKET_NAME" --policy "$POLICY_JSON"

# 4. Balisage automatique du compartiment S3
aws s3api put-bucket-tagging \
  --bucket "$BUCKET_NAME" \
  --tagging "TagSet=[{Key=${TAG_KEY},Value=${TAG_VALUE}},{Key=Matricule,Value=${MATRICULE}}]"

# 5. Création ou mise à jour du journal CloudTrail multi-régions avec validation d'intégrité
if aws cloudtrail describe-trails --trail-name-list "$TRAIL_NAME" --region "$REGION" \
  --query 'trailList[0].Name' --output text 2>/dev/null | grep -qx "$TRAIL_NAME"; then
  aws cloudtrail update-trail \
    --name "$TRAIL_NAME" \
    --s3-bucket-name "$BUCKET_NAME" \
    --is-multi-region-trail \
    --enable-log-file-validation \
    --region "$REGION" >/dev/null
else
  aws cloudtrail create-trail \
    --name "$TRAIL_NAME" \
    --s3-bucket-name "$BUCKET_NAME" \
    --is-multi-region-trail \
    --enable-log-file-validation \
    --region "$REGION" >/dev/null
fi

TRAIL_ARN="$(aws cloudtrail describe-trails \
  --trail-name-list "$TRAIL_NAME" \
  --region "$REGION" \
  --query 'trailList[0].TrailARN' \
  --output text)"

# 6. Balisage automatique du journal CloudTrail et démarrage de la collecte
aws cloudtrail add-tags \
  --region "$REGION" \
  --resource-id "$TRAIL_ARN" \
  --tags-list "Key=${TAG_KEY},Value=${TAG_VALUE}" "Key=Matricule,Value=${MATRICULE}"

aws cloudtrail start-logging --name "$TRAIL_NAME" --region "$REGION"

# 7. Sauvegarde des paramètres locaux pour les scripts d'export et de nettoyage
cat <<EOF > "$ENV_FILE"
ACCOUNT_ID="${ACCOUNT_ID}"
REGION="${REGION}"
MATRICULE="${MATRICULE}"
BUCKET_NAME="${BUCKET_NAME}"
TRAIL_NAME="${TRAIL_NAME}"
TAG_KEY="${TAG_KEY}"
TAG_VALUE="${TAG_VALUE}"
EOF

IS_LOGGING="$(aws cloudtrail get-trail-status \
  --name "$TRAIL_NAME" \
  --region "$REGION" \
  --query 'IsLogging' \
  --output text)"

echo "=== Suivi opérationnel (IsLogging=${IS_LOGGING}) ==="
