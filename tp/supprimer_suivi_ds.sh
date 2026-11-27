#!/usr/bin/env bash
set -euo pipefail

if [ -f ~/.ds_cloudtrail.env ]; then
  source ~/.ds_cloudtrail.env
else
  read -r -p "Entrez votre matricule (identique à celui du devoir) : " RAW_MATRICULE
  MATRICULE=$(echo "$RAW_MATRICULE" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-30)
  ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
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
