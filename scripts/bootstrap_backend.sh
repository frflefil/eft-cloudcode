#!/usr/bin/env bash
# ==============================================================================
# Bootstrap idempotente del Backend Remoto S3 para Terraform (IE2.3.1)
# ==============================================================================
# Crea el bucket S3 de estado remoto con versionamiento, cifrado SSE-S3 y
# bloqueo de acceso público, y regenera backend/{dev,qa,staging,prod}.hcl
# automáticamente usando el Account ID actual de AWS Academy Learner Lab.

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
PREFIX="${TF_STATE_PREFIX:-duoc-caro-flefil-tfstate}"

ACCOUNT_ID="$(aws sts get-caller-identity --query 'Account' --output text)"
BUCKET_NAME="${PREFIX}-${ACCOUNT_ID}"

echo "[1/4] Cuenta AWS detectada: ${ACCOUNT_ID} | Región: ${REGION}"
echo "[2/4] Verificando o creando bucket S3 de estado: ${BUCKET_NAME}"

if aws s3api head-bucket --bucket "${BUCKET_NAME}" 2>/dev/null; then
  echo "      -> El bucket ${BUCKET_NAME} ya existe."
else
  if [ "${REGION}" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "${BUCKET_NAME}" --region "${REGION}" >/dev/null
  else
    aws s3api create-bucket --bucket "${BUCKET_NAME}" --region "${REGION}" \
      --create-bucket-configuration LocationConstraint="${REGION}" >/dev/null
  fi
  echo "      -> Bucket ${BUCKET_NAME} creado correctamente."
fi

echo "[3/4] Habilitando versionamiento, cifrado AES256 y Public Access Block..."
aws s3api put-bucket-versioning \
  --bucket "${BUCKET_NAME}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption \
  --bucket "${BUCKET_NAME}" \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "AES256"}
    }]
  }'

aws s3api put-public-access-block \
  --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

echo "[4/4] Actualizando archivos backend/*.hcl..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
mkdir -p "${ROOT_DIR}/backend"

for ENV in dev qa staging prod; do
  cat > "${ROOT_DIR}/backend/${ENV}.hcl" <<EOF
bucket = "${BUCKET_NAME}"
key    = "eft/${ENV}/terraform.tfstate"
region = "${REGION}"
EOF
done

echo ""
echo "Backend S3 listo: s3://${BUCKET_NAME}"
echo "Siguiente paso:"
echo "  terraform init -reconfigure -backend-config=backend/dev.hcl"
