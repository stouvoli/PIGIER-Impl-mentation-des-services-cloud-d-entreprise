#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="${HOME}/.ds_cloudtrail.env"
if [[ -f "$ENV_FILE" ]]; then
  source "$ENV_FILE"
else
  RAW_MATRICULE="${1:-}"
  if [[ -z "$RAW_MATRICULE" ]]; then
    read -r -p "Fichier d'environnement absent. Entrez votre matricule : " RAW_MATRICULE
  fi
  MATRICULE="$(echo "$RAW_MATRICULE" | tr -d '[:space:]')"

  if [[ -z "$MATRICULE" ]] || ! [[ "$MATRICULE" =~ ^[0-9]+$ ]]; then
    echo "Erreur : le matricule doit contenir uniquement des chiffres." >&2
    exit 1
  fi

  ACCOUNT_ID="$(aws sts get-caller-identity --no-cli-pager --query Account --output text)"
  REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region || true)}}"
  REGION="${REGION:-us-east-1}"
  TRAIL_NAME="trail-ds-${MATRICULE}"
  BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"
fi

echo "=== Suppression du suivi CloudTrail du devoir ==="
echo "Trail  : ${TRAIL_NAME}"
echo "Bucket : ${BUCKET_NAME}"
echo "Région : ${REGION}"

# 1. Arrêt et suppression du trail uniquement (ne touche pas aux autres trails du compte)
if aws cloudtrail describe-trails --no-cli-pager --trail-name-list "${TRAIL_NAME}" --region "${REGION}" \
  --query 'trailList[0].Name' --output text 2>/dev/null | grep -qx "${TRAIL_NAME}"; then
  aws cloudtrail stop-logging --no-cli-pager --name "${TRAIL_NAME}" --region "${REGION}" || true
  aws cloudtrail delete-trail --no-cli-pager --name "${TRAIL_NAME}" --region "${REGION}"
  echo "Trail ${TRAIL_NAME} supprimé."
else
  echo "Trail ${TRAIL_NAME} déjà absent."
fi

# 2. Vidage et suppression du compartiment de logs du devoir
if aws s3api head-bucket --no-cli-pager --bucket "${BUCKET_NAME}" --region "${REGION}" 2>/dev/null; then
  aws s3 rb "s3://${BUCKET_NAME}" --force --region "${REGION}" --no-cli-pager
  echo "Compartiment ${BUCKET_NAME} supprimé."
else
  echo "Compartiment ${BUCKET_NAME} déjà absent."
fi

# 3. Nettoyage du fichier d'environnement local
rm -f "${ENV_FILE}"
echo "=== Suppression du suivi terminée ==="
