#!/usr/bin/env bash
set -euo pipefail

if [[ -f "${HOME}/.ds_cloudtrail.env" ]]; then
  source "${HOME}/.ds_cloudtrail.env"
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
  REGION="${AWS_REGION:-$(aws configure get region || true)}"
  REGION="${REGION:-us-east-1}"
  TRAIL_NAME="trail-ds-${MATRICULE}"
  BUCKET_NAME="ds-ct-logs-${MATRICULE}-${ACCOUNT_ID}"
fi

# 1. Arrêt de la journalisation (conserve le trail et le bucket S3 pour vérification J+7)
aws cloudtrail stop-logging --no-cli-pager --name "${TRAIL_NAME}" --region "${REGION}"
echo "Journalisation arrêtée sur ${TRAIL_NAME} (ressources conservées dans S3)."

# 2. Synchronisation locale des journaux et digests cryptographiques
EXPORT_DIR="/tmp/export_ct_${MATRICULE}"
ZIP_PATH="${HOME}/${MATRICULE}_cloudtrail_logs.zip"

rm -rf "${EXPORT_DIR}" "${ZIP_PATH}"
mkdir -p "${EXPORT_DIR}"

aws s3 sync "s3://${BUCKET_NAME}/AWSLogs/${ACCOUNT_ID}" "${EXPORT_DIR}" --region "${REGION}"

# Sécurité : si aucun événement de données S3 n'a été généré (cas du Sujet 2 sans action S3),
# créer un manifeste pour éviter l'échec de zip (code 12) sur un répertoire vide
if [[ -z "$(ls -A "${EXPORT_DIR}")" ]]; then
  cat <<MANIFEST > "${EXPORT_DIR}/export_manifest.txt"
Matricule : ${MATRICULE}
Compte    : ${ACCOUNT_ID}
Région    : ${REGION}
Trail     : ${TRAIL_NAME}
Bucket    : ${BUCKET_NAME}
DateUTC   : $(date -u +"%Y-%m-%dT%H:%M:%SZ")
Note      : Aucun fichier de journal S3 présent dans AWSLogs/${ACCOUNT_ID} au moment de l'export.
MANIFEST
fi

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
