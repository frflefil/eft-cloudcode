#!/usr/bin/env bash
# ==============================================================================
# Bootstrap idempotente de Buckets S3 en AWS Academy Learner Lab (IE2.3.1)
# ==============================================================================
# 1) Crea el bucket S3 del Backend Remoto (terraform.tfstate) con versionamiento,
#    cifrado AES256 y Public Access Block.
# 2) Crea el bucket S3 de Assets Estáticos consumido por Terraform vía
#    data "aws_s3_bucket" + resource "aws_s3_object" (evita el bloqueo SCP de
#    AWS Academy Learner Lab sobre s3:GetBucketObjectLockConfiguration en aws_s3_bucket).
# 3) Regenera automáticamente backend/{dev,qa,staging,prod}.hcl.

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
STATE_PREFIX="${TF_STATE_PREFIX:-duoc-caro-flefil-tfstate}"
ASSETS_PREFIX="${TF_ASSETS_PREFIX:-duoc-caro-flefil-assets}"

ACCOUNT_ID="$(aws sts get-caller-identity --query 'Account' --output text)"
STATE_BUCKET="${STATE_PREFIX}-${ACCOUNT_ID}"
ASSETS_BUCKET="${ASSETS_PREFIX}-${ACCOUNT_ID}"

ensure_secure_bucket() {
  local bucket_name="$1"
  local label="$2"

  echo "  -> Verificando o creando bucket ${label}: ${bucket_name}"
  if aws s3api head-bucket --bucket "${bucket_name}" 2>/dev/null >/dev/null; then
    echo "     El bucket ${bucket_name} ya existe."
  else
    if [ "${REGION}" = "us-east-1" ]; then
      aws s3api create-bucket --bucket "${bucket_name}" --region "${REGION}" >/dev/null
    else
      aws s3api create-bucket --bucket "${bucket_name}" --region "${REGION}" \
        --create-bucket-configuration LocationConstraint="${REGION}" >/dev/null
    fi
    echo "     Bucket ${bucket_name} creado correctamente."
  fi

  aws s3api put-bucket-versioning \
    --bucket "${bucket_name}" \
    --versioning-configuration Status=Enabled

  aws s3api put-bucket-encryption \
    --bucket "${bucket_name}" \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "AES256"}
      }]
    }'

  aws s3api put-public-access-block \
    --bucket "${bucket_name}" \
    --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
}

echo "[1/3] Cuenta AWS detectada: ${ACCOUNT_ID} | Región: ${REGION}"
echo "[2/3] Configurando buckets S3 endurecidos (versionamiento + AES256 + Public Access Block)..."
ensure_secure_bucket "${STATE_BUCKET}" "Backend Remoto (tfstate)"
ensure_secure_bucket "${ASSETS_BUCKET}" "Assets de Plataforma"

echo "[3/3] Actualizando archivos backend/*.hcl..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
mkdir -p "${ROOT_DIR}/backend"

for ENV in dev qa staging prod; do
  cat > "${ROOT_DIR}/backend/${ENV}.hcl" <<EOF
bucket = "${STATE_BUCKET}"
key    = "eft/${ENV}/terraform.tfstate"
region = "${REGION}"
EOF
done

echo ""
echo "Backend S3 listo : s3://${STATE_BUCKET}"
echo "Bucket Assets S3 : s3://${ASSETS_BUCKET}"
echo "Siguiente paso:"
echo "  terraform init -reconfigure -backend-config=backend/dev.hcl"
