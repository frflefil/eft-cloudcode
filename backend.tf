# ==============================================================================
# BACKEND REMOTO S3 (CONFIGURACIÓN PARCIAL - IE2.3.1 / IE2.3.2)
# ==============================================================================
# Se utiliza configuración parcial para evitar hardcodear el bucket/clave en el
# código y permitir aislar el archivo terraform.tfstate por ambiente:
#
#   1. Crear bucket de estado (una vez por cuenta AWS):
#        ./scripts/bootstrap_backend.sh
#
#   2. Inicializar apuntando al ambiente deseado:
#        terraform init -reconfigure -backend-config=backend/dev.hcl
#
#   3. Migrar un estado local existente hacia S3:
#        terraform init -migrate-state -backend-config=backend/dev.hcl
#
# Nota: use_lockfile = true habilita bloqueo nativo en S3 (Terraform >= 1.10),
# garantizando integridad y consistencia sin requerir DynamoDB en AWS Learner Lab.

terraform {
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
