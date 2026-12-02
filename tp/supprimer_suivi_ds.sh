#!/usr/bin/env bash
set -euo pipefail

if [ -f ~/.ds_cloudtrail.env ]; then
  source ~/.ds_cloudtrail.env
else
  read -r -p "Entrez votre matricule (identique à celui du devoir) : " RAW_MATRICULE
  MATRICULE=$(echo "$RAW_MATRICULE" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-30)
  ACCOUNT_ID=$(aws sts get-caller-identity --no-cli-pager --query Account --output text)
  REGION="${AWS_REGION:-$(aws configure get region || true)}"
  REGION="${REGION:-us-east-1}"
  TRAIL_NAME="trail-ds-${MATRICULE}"
  BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"
fi

echo "Ressources ciblées pour suppression :"
echo "  Trail  : ${TRAIL_NAME} (${REGION})"
echo "  Bucket : ${BUCKET_NAME}"
read -r -p "Confirmez-vous avoir reçu l'accord de l'enseignant (J+7) ? [oui/non] : " CONFIRM

if [ "${CONFIRM}" != "oui" ]; then
  echo "Opération annulée."
  exit 0
fi

echo "=== Suppression du suivi CloudTrail ==="

# 1. Arrêt et suppression du journal CloudTrail
if aws cloudtrail describe-trails --no-cli-pager --trail-name-list "$TRAIL_NAME" --region "$REGION" \
  --query 'trailList[0].Name' --output text 2>/dev/null | grep -qx "$TRAIL_NAME"; then
  aws cloudtrail stop-logging --no-cli-pager --name "$TRAIL_NAME" --region "$REGION" || true
  aws cloudtrail delete-trail --no-cli-pager --name "$TRAIL_NAME" --region "$REGION"
  echo "Trail supprimé : ${TRAIL_NAME}"
else
  echo "Trail introuvable (déjà supprimé) : ${TRAIL_NAME}"
fi

# 2. Vidage et suppression du compartiment S3 de journaux
if aws s3api head-bucket --no-cli-pager --bucket "$BUCKET_NAME" 2>/dev/null; then
  aws s3 rb "s3://${BUCKET_NAME}" --force
  echo "Bucket S3 vidé et supprimé : ${BUCKET_NAME}"
else
  echo "Bucket S3 introuvable (déjà supprimé) : ${BUCKET_NAME}"
fi

# 3. Suppression du fichier de variables locales
rm -f ~/.ds_cloudtrail.env
echo "Fichier local supprimé : ~/.ds_cloudtrail.env"

echo "=== Nettoyage du suivi terminé ==="
