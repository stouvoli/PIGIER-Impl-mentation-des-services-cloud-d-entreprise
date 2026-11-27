#!/usr/bin/env bash
set -euo pipefail

if [ -f ~/.ds_cloudtrail.env ]; then
  source ~/.ds_cloudtrail.env
else
  read -r -p "Fichier d'environnement absent. Entrez votre matricule : " RAW_MATRICULE
  MATRICULE=$(echo "$RAW_MATRICULE" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-30)
  ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
  REGION="${AWS_REGION:-$(aws configure get region || true)}"
  REGION="${REGION:-us-east-1}"
  TRAIL_NAME="trail-ds-${MATRICULE}"
  BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"
fi

# 1. Arrêt de la journalisation (conserve le trail et le bucket S3 pour vérification J+7)
aws cloudtrail stop-logging --name "${TRAIL_NAME}" --region "${REGION}"
echo "Journalisation arrêtée sur ${TRAIL_NAME} (ressources conservées dans S3)."

# 2. Synchronisation locale des journaux et digests cryptographiques
EXPORT_DIR="/tmp/export_ct_${MATRICULE}"
ZIP_PATH="${HOME}/${MATRICULE}_cloudtrail_logs.zip"

rm -rf "${EXPORT_DIR}" "${ZIP_PATH}"
mkdir -p "${EXPORT_DIR}"

aws s3 sync "s3://${BUCKET_NAME}/AWSLogs/${ACCOUNT_ID}" "${EXPORT_DIR}" --region "${REGION}"

# 3. Génération de l'archive ZIP à déposer sur Moodle
(cd "${EXPORT_DIR}" && zip -rq "${ZIP_PATH}" .)
rm -rf "${EXPORT_DIR}"

echo "============================================================"
echo "Archive prête : ${ZIP_PATH}"
echo "Dans CloudShell : Actions > Télécharger un fichier"
echo "Chemin exact   : ${ZIP_PATH}"
echo "IMPORTANT : Ne lancez PAS supprimer_suivi_ds.sh avant J+7"
echo "            et validation de l'enseignant."
echo "============================================================"

