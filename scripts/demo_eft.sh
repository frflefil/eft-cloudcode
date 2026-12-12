#!/usr/bin/env bash
# ==============================================================================
# SCRIPT MAESTRO DE IMPLEMENTACIÓN, PRUEBAS EN VIVO Y DESTROY — EFT AUY1103
# ==============================================================================
# Uso:
#   ./scripts/demo_eft.sh <fase> [--auto]
#
# Fases disponibles:
#   bootstrap   Verifica AWS Learner Lab y crea/configura el backend remoto S3
#   validate    Ejecuta init, fmt -check, validate y plan de los 4 ambientes
#   apply       Despliega el ambiente dev en AWS
#   test        Espera health checks y prueba en vivo ALB web, Docker API, S3, State y RDS
#   drift       Simula drift manual en AWS, lo detecta (refresh-only) y lo corrige
#   debug       Demuestra terraform console, TF_LOG=INFO y validaciones defensivas
#   item2       Aplica mejora parametrizada en vivo (3 backends + regla SG 8080 + plan región)
#   destroy     Desmantela toda la infraestructura y verifica state vacío (aparte de all/auto)
#   all         Ejecuta bootstrap -> ... -> item2 CON pausas interactivas (SIN destroy)
#   auto        Ejecuta bootstrap -> ... -> item2 SIN intervención ni pausas (SIN destroy)
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

EVID_DIR="${ROOT_DIR}/evidencias"
mkdir -p "${EVID_DIR}"

AUTO_MODE=false
PHASE="${1:-help}"
if [[ "${2:-}" == "--auto" ]] || [[ "${1:-}" == "--auto" ]]; then
  AUTO_MODE=true
fi

# Colores para presentación en vivo
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
MAGENTA='\033[0;35m'
RED='\033[0;31m'
BOLD='\033[1m'
NC='\033[0m'

# URLs base dinámicas para enlaces clicables de GitHub y Consola AWS
REPO_URL="$(git remote get-url origin 2>/dev/null | sed -E 's|\.git$||' || echo "https://github.com/frflefil/eft-cloudcode")"
AWS_REGION_UI="${AWS_REGION:-us-east-1}"

banner() {
  echo -e "\n${CYAN}${BOLD}================================================================================${NC}"
  echo -e "${CYAN}${BOLD}  $1${NC}"
  echo -e "${CYAN}${BOLD}================================================================================${NC}"
}

ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
info() { echo -e "${YELLOW}[INFO]${NC} $1"; }
fail() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

evidence_box() {
  local title="$1"
  shift
  echo -e "\n${MAGENTA}${BOLD}┌─ EVIDENCIAS PARA MOSTRAR AL DOCENTE: ${title}${NC}"
  for line in "$@"; do
    echo -e "${MAGENTA}│${NC}  ${line}"
  done
  echo -e "${MAGENTA}${BOLD}└──────────────────────────────────────────────────────────────────────────────${NC}"
}

get_account_id() {
  aws sts get-caller-identity --query Account --output text 2>/dev/null || echo "<ACCOUNT_ID>"
}

check_aws_credentials() {
  local current_phase="$1"
  if ! aws sts get-caller-identity >/dev/null 2>&1; then
    echo -e "\n${RED}${BOLD}================================================================================${NC}"
    echo -e "${RED}${BOLD}  [CREDENCIALES AWS VENCIDAS O INVÁLIDAS]${NC}"
    echo -e "${RED}${BOLD}================================================================================${NC}"
    echo -e "${YELLOW}El token temporal de AWS Academy Learner Lab caducó o ~/.aws/credentials no es válido.${NC}"
    echo -e "${YELLOW}No se ha perdido ningún avance: tu terraform.tfstate sigue intacto en S3.${NC}\n"
    echo -e "Pasos para recuperar en 30 segundos:"
    echo -e "  1. En AWS Academy Learner Lab haz clic en 'Start Lab' hasta que el círculo esté en verde."
    echo -e "  2. Copia las nuevas credenciales desde 'AWS Details -> AWS CLI -> Show' en ~/.aws/credentials."
    echo -e "  3. Reanuda exactamente en esta fase ejecutando:"
    echo -e "       ${BOLD}./scripts/demo_eft.sh ${current_phase}${NC}\n"
    exit 1
  fi
}

pause_step() {
  if [[ "${AUTO_MODE}" == "false" ]]; then
    echo ""
    read -r -p ">>> Presiona ENTER para continuar con la siguiente fase..." _
  fi
}

wait_http_200() {
  local url="$1"
  local label="$2"
  local max_attempts="${3:-45}"
  local sleep_secs="${4:-10}"

  info "Esperando HTTP 200 en ${label} (${url})..."
  for ((i=1; i<=max_attempts; i++)); do
    local code
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "${url}" || echo "000")"
    if [[ "${code}" == "200" ]]; then
      ok "${label} respondió HTTP 200 (intento ${i}/${max_attempts})."
      return 0
    fi
    printf "  [%02d/%02d] Estado actual: HTTP %s (esperando %ss...)\n" "${i}" "${max_attempts}" "${code}" "${sleep_secs}"
    sleep "${sleep_secs}"
  done
  fail "${label} no respondió HTTP 200 tras ${max_attempts} intentos."
}

wait_backend_nodes() {
  local url="$1"
  local expected_count="$2"
  local max_attempts="${3:-40}"
  local sleep_secs="${4:-10}"

  info "Verificando que los ${expected_count} nodos Backend Docker respondan tras el ALB (${url})..."
  for ((attempt=1; attempt<=max_attempts; attempt++)); do
    local seen=""
    for _ in 1 2 3 4 5 6 7 8; do
      local body
      body="$(curl -s --max-time 5 "${url}" || true)"
      local nid
      nid="$(echo "${body}" | jq -r '.node_id // empty' 2>/dev/null || true)"
      if [[ -n "${nid}" ]]; then
        seen="${seen}${nid}"$'\n'
      fi
    done
    local unique_count
    unique_count="$(printf "%s" "${seen}" | sort -u | grep -c . || true)"
    if [[ "${unique_count}" -ge "${expected_count}" ]]; then
      ok "Se detectaron ${unique_count}/${expected_count} nodos Backend Docker saludables respondiendo en balanceo!"
      return 0
    fi
    printf "  [%02d/%02d] Nodos activos detectados: %s/%s (Docker compilando o registrando target, esperando %ss...)\n" \
      "${attempt}" "${max_attempts}" "${unique_count}" "${expected_count}" "${sleep_secs}"
    sleep "${sleep_secs}"
  done
  fail "Solo se detectaron menos de ${expected_count} nodos tras ${max_attempts} intentos."
}

# ------------------------------------------------------------------------------
# FASE 1: BOOTSTRAP BACKEND S3
# ------------------------------------------------------------------------------
phase_bootstrap() {
  check_aws_credentials "bootstrap"
  banner "FASE 1 — Verificación AWS Learner Lab y Bootstrap de Backend Remoto S3 (IE2.3.1)"
  aws sts get-caller-identity | tee "${EVID_DIR}/01_aws_identity.txt"
  terraform version | tee "${EVID_DIR}/01_terraform_version.txt"
  ./scripts/bootstrap_backend.sh | tee "${EVID_DIR}/01_bootstrap_backend.txt"
  ok "Backend S3 preparado y archivos backend/*.hcl actualizados."

  local account_id state_bucket assets_bucket
  account_id="$(get_account_id)"
  state_bucket="duoc-caro-flefil-tfstate-${account_id}"
  assets_bucket="duoc-caro-flefil-assets-${account_id}"

  evidence_box "FASE 1 — Bootstrap y Backend S3 (IE2.3.1)" \
    "AWS S3 State Bucket : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&tab=properties" \
    "AWS S3 Assets Bucket: https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${assets_bucket}?region=${AWS_REGION_UI}&tab=properties" \
    "GitHub backend.tf   : ${REPO_URL}/blob/main/backend.tf" \
    "GitHub bootstrap.sh : ${REPO_URL}/blob/main/scripts/bootstrap_backend.sh" \
    "Evidencia local     : evidencias/01_bootstrap_backend.txt"
}

# ------------------------------------------------------------------------------
# FASE 2: INIT, FMT, VALIDATE Y PLAN MULTI-AMBIENTE (4 AMBIENTES)
# ------------------------------------------------------------------------------
phase_validate() {
  check_aws_credentials "validate"
  banner "FASE 2 — Init Backend S3, Formato, Validación y Planes Multi-Ambiente (IL2.1 / IE5.2)"
  terraform init -reconfigure -input=false -backend-config=backend/dev.hcl | tee "${EVID_DIR}/02_terraform_init.txt"
  terraform fmt -check -recursive | tee "${EVID_DIR}/02_terraform_fmt.txt"
  terraform validate | tee "${EVID_DIR}/02_terraform_validate.txt"

  for env in dev qa staging prod; do
    info "Ejecutando terraform plan para ambiente: ${env}..."
    terraform plan -refresh=false -input=false -no-color -var-file="environments/${env}.tfvars" \
      > "${EVID_DIR}/02_plan_${env}.txt"
    grep -E '^(Plan:|No changes\.)' "${EVID_DIR}/02_plan_${env}.txt" || echo "  -> Plan guardado en evidencias/02_plan_${env}.txt"
  done
  ok "Los 4 ambientes (dev, qa, staging, prod) validaron y planificaron sin errores."

  evidence_box "FASE 2 — Validación y Planes Multi-Ambiente (IL2.1.1 / IE5.2)" \
    "GitHub locals.tf    : ${REPO_URL}/blob/main/locals.tf" \
    "GitHub variables.tf : ${REPO_URL}/blob/main/variables.tf" \
    "GitHub environments : ${REPO_URL}/tree/main/environments" \
    "GitHub staging.tfvars: ${REPO_URL}/blob/main/environments/staging.tfvars" \
    "Evidencias locales  : evidencias/02_terraform_validate.txt | evidencias/02_plan_{dev,qa,staging,prod}.txt"
}

# ------------------------------------------------------------------------------
# FASE 3: APPLY EN VIVO (AMBIENTE DEV)
# ------------------------------------------------------------------------------
phase_apply() {
  check_aws_credentials "apply"
  banner "FASE 3 — Despliegue en Vivo de Infraestructura dev en AWS (IL2.1 / IE3.1)"
  terraform plan -input=false -no-color -var-file=environments/dev.tfvars -out=dev.tfplan
  terraform apply -input=false -no-color dev.tfplan | tee "${EVID_DIR}/03_terraform_apply_dev.txt"
  rm -f dev.tfplan
  terraform state list | tee "${EVID_DIR}/03_state_list_dev.txt"
  terraform output -no-color | tee "${EVID_DIR}/03_outputs_dev.txt"
  ok "Despliegue de dev completado y registrado en el backend remoto S3."

  local account_id state_bucket web_url api_url rds_endpoint
  account_id="$(get_account_id)"
  state_bucket="duoc-caro-flefil-tfstate-${account_id}"
  web_url="$(terraform output -raw alb_sitio_estatico_url)"
  api_url="$(terraform output -raw alb_backends_api_url)"
  rds_endpoint="$(terraform output -raw rds_endpoint)"

  evidence_box "FASE 3 — Despliegue dev y State Remoto S3 (IL2.1.2 / IE2.3.1 / IL4.1)" \
    "Web Estático (ALB)  : ${web_url}" \
    "Backends API (ALB)  : ${api_url}" \
    "RDS Endpoint (TCP)  : ${rds_endpoint}  (puerto MySQL 3306, no HTTP)" \
    "AWS Consola RDS     : https://${AWS_REGION_UI}.console.aws.amazon.com/rds/home?region=${AWS_REGION_UI}#database:id=duoc-caro-flefil-dev-mysql;is-cluster=false" \
    "AWS S3 tfstate real : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&prefix=eft/dev/" \
    "AWS Consola VPC     : https://${AWS_REGION_UI}.console.aws.amazon.com/vpcconsole/home?region=${AWS_REGION_UI}#vpcs:" \
    "AWS Consola EC2     : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#Instances:" \
    "GitHub módulos      : ${REPO_URL}/blob/main/network.tf | ${REPO_URL}/tree/main/modules" \
    "Evidencias locales  : evidencias/03_outputs_dev.txt | evidencias/03_state_list_dev.txt"
}

# ------------------------------------------------------------------------------
# FASE 4: TESTS EN VIVO (ALB WEB, DOCKER ROUND-ROBIN, S3 ASSETS, S3 STATE, RDS)
# ------------------------------------------------------------------------------
phase_test() {
  check_aws_credentials "test"
  banner "FASE 4 — Pruebas Operativas en Vivo sobre AWS (IE3.1 / IE2.3.1 / IL4.1)"

  local web_url api_url bucket_assets rds_endpoint rds_host rds_port account_id state_bucket
  web_url="$(terraform output -raw alb_sitio_estatico_url)"
  api_url="$(terraform output -raw alb_backends_api_url)"
  bucket_assets="$(terraform output -json s3_assets_bucket | jq -r '.bucket_name')"
  rds_endpoint="$(terraform output -raw rds_endpoint)"
  rds_host="${rds_endpoint%:*}"
  rds_port="${rds_endpoint##*:}"
  account_id="$(aws sts get-caller-identity --query Account --output text)"
  state_bucket="duoc-caro-flefil-tfstate-${account_id}"

  {
    echo "=== PRUEBAS EN VIVO EFT — $(date -Iseconds) ==="
    echo "ALB Web Estático : ${web_url}"
    echo "ALB Backends API : ${api_url}"
    echo "Bucket S3 Assets : ${bucket_assets}"
    echo "Bucket S3 State  : ${state_bucket}"
    echo "RDS Endpoint     : ${rds_endpoint}"
  } | tee "${EVID_DIR}/04_tests_en_vivo.txt"

  # 1. Test Sitio Estático Nginx vía ALB
  wait_http_200 "${web_url}/status.json" "ALB Sitio Web Estático" 36 10
  {
    echo ""
    echo "--- [1] Respuesta ALB Sitio Estático (/status.json) ---"
    curl -s "${web_url}/status.json" | jq .
    echo "--- [1b] Título HTML Sitio Estático (/) ---"
    curl -s "${web_url}/" | grep -E '<title>|<h1>|<div class="badge">' || true
  } | tee -a "${EVID_DIR}/04_tests_en_vivo.txt"

  # 2. Test Backends Docker Round-Robin vía ALB
  wait_http_200 "${api_url}/health.json" "ALB Backends Docker API" 45 10
  wait_backend_nodes "${api_url}/health.json" 2 30 10
  {
    echo ""
    echo "--- [2] Balanceo Round-Robin Backends Docker (6 peticiones) ---"
    for n in 1 2 3 4 5 6; do
      printf "Petición #%d -> %s\n" "${n}" "$(curl -s "${api_url}/health.json")"
    done
  } | tee -a "${EVID_DIR}/04_tests_en_vivo.txt"

  # 3. Test Bucket S3 de Assets (Módulo Registry terraform-aws-modules/s3-bucket/aws)
  {
    echo ""
    echo "--- [3] Objetos en Bucket S3 de Assets (${bucket_assets}) ---"
    aws s3 ls "s3://${bucket_assets}/" --recursive
    echo "--- Contenido de manifests/dev-platform.json ---"
    aws s3 cp "s3://${bucket_assets}/manifests/dev-platform.json" - | jq .
  } | tee -a "${EVID_DIR}/04_tests_en_vivo.txt"

  # 4. Test Backend Remoto S3 (terraform.tfstate real en S3)
  {
    echo ""
    echo "--- [4] Archivo terraform.tfstate en Backend Remoto S3 (${state_bucket}) ---"
    aws s3 ls "s3://${state_bucket}/eft/dev/"
  } | tee -a "${EVID_DIR}/04_tests_en_vivo.txt"

  # 5. Test Conectividad y Handshake RDS MySQL 8.0
  {
    echo ""
    echo "--- [5] Conectividad TCP y Handshake RDS MySQL (${rds_host}:${rds_port}) ---"
    nc -zv -w 5 "${rds_host}" "${rds_port}" 2>&1
    python3 - "${rds_host}" "${rds_port}" << 'PYEOF'
import socket, sys
host, port = sys.argv[1], int(sys.argv[2])
with socket.create_connection((host, port), timeout=5) as s:
    pkt = s.recv(128)
    # Paquete inicial MySQL: 4 bytes header + 1 byte protocolo + versión null-terminated
    ver = pkt[5:].split(b"\x00", 1)[0].decode("utf-8", errors="replace")
    print(f"Handshake MySQL exitoso -> Versión detectada en RDS: {ver}")
PYEOF
  } | tee -a "${EVID_DIR}/04_tests_en_vivo.txt"

  ok "Todas las pruebas en vivo (ALB Web, Docker Round-Robin, S3 Assets, State S3 y RDS MySQL) pasaron exitosamente."

  evidence_box "FASE 4 — Pruebas en Vivo (IE3.1.1 / IE3.1.2 / IL4.1)" \
    "Navegador Sitio Web : ${web_url}" \
    "Navegador JSON Web  : ${web_url}/status.json" \
    "Navegador API Docker: ${api_url}  (recargar F5 para ver round-robin)" \
    "Navegador API Health: ${api_url}/health.json" \
    "AWS Target Groups   : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#TargetGroups:" \
    "AWS S3 Assets       : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${bucket_assets}?region=${AWS_REGION_UI}&prefix=manifests/" \
    "AWS S3 State        : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&prefix=eft/dev/" \
    "AWS RDS MySQL       : https://${AWS_REGION_UI}.console.aws.amazon.com/rds/home?region=${AWS_REGION_UI}#databases:" \
    "GitHub data.tf      : ${REPO_URL}/blob/main/data.tf | ${REPO_URL}/blob/main/storage.tf" \
    "Evidencia local     : evidencias/04_tests_en_vivo.txt"
}

# ------------------------------------------------------------------------------
# FASE 5: SIMULACIÓN Y CORRECCIÓN DE DRIFT (IE2.3.2 — 10%)
# ------------------------------------------------------------------------------
phase_drift() {
  check_aws_credentials "drift"
  banner "FASE 5 — Simulación, Detección y Corrección de Discrepancias / Drift (IE2.3.2)"

  local sg_web_id
  sg_web_id="$(terraform output -json security_groups_ids | jq -r '.static_web')"
  info "Inyectando cambio manual (drift) en AWS fuera de Terraform sobre SG ${sg_web_id}..."

  {
    echo "=== [1] Inyección de Drift Manual en AWS ==="
    echo "aws ec2 create-tags --resources ${sg_web_id} --tags Key=ManualDrift,Value=CambioFueraDeIaC"
    aws ec2 create-tags --resources "${sg_web_id}" --tags Key=ManualDrift,Value=CambioFueraDeIaC

    echo ""
    echo "=== [2] Detección de Drift con terraform plan -refresh-only ==="
    terraform plan -refresh-only -input=false -no-color -var-file=environments/dev.tfvars

    echo ""
    echo "=== [3] Reconciliación Declarativa con terraform apply ==="
    terraform apply -auto-approve -input=false -no-color -var-file=environments/dev.tfvars

    echo ""
    echo "=== [4] Verificación de Idempotencia post-corrección ==="
    terraform plan -input=false -no-color -var-file=environments/dev.tfvars
  } | tee "${EVID_DIR}/05_drift_deteccion_y_correccion.txt"

  ok "Discrepancia (drift) detectada, corregida declarativamente e idempotencia confirmada."

  evidence_box "FASE 5 — Detección y Corrección de Drift (IE2.3.2)" \
    "AWS Security Group  : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#SecurityGroup:groupId=${sg_web_id}" \
    "GitHub Bitácora     : ${REPO_URL}/blob/main/BITACORA_DEPURACION.md" \
    "Evidencia local     : evidencias/05_drift_deteccion_y_correccion.txt"
}

# ------------------------------------------------------------------------------
# FASE 6: DEBUGGING EN VIVO (IL3.3.1 / IL3.3.2 — 15%)
# ------------------------------------------------------------------------------
phase_debug() {
  check_aws_credentials "debug"
  banner "FASE 6 — Técnicas de Debugging: terraform console, TF_LOG y Validaciones (IL3.3)"

  {
    echo "=== [1] Evaluación Interactiva de Funciones Internas en terraform console ==="
    echo '{ prefijo = local.prefijo, subredes_publicas = local.subredes_publicas, subredes_datos = local.subredes_datos, mapa_az_subred_publica = local.mapa_az_subred_publica, mascara_red_vpc = local.mascara_red_vpc, gateway_subred_primaria = local.gateway_subred_primaria, reglas_ec2_filtradas = [for r in local.reglas_ec2_filtradas : "${r.nombre}:${r.from_port}"] }' \
      | terraform console -var-file=environments/dev.tfvars

    echo ""
    echo "=== [2] Prueba Defensiva 1: Ambiente inválido (atrapado por validation) ==="
    terraform plan -refresh=false -input=false -no-color -var="environment=invalido" 2>&1 || true

    echo ""
    echo "=== [3] Prueba Defensiva 2: CIDR /24 incompatible con cidrsubnet(..., 8, ...) ==="
    terraform plan -refresh=false -input=false -no-color -var-file=environments/dev.tfvars -var="vpc_cidr=10.40.1.0/24" 2>&1 || true

    echo ""
    echo "=== [4] Prueba Defensiva 3: Precondición de prod prohibiendo t3.micro ==="
    terraform plan -refresh=false -input=false -no-color -var-file=environments/prod.tfvars -var="ec2_instance_type_override=t3.micro" 2>&1 | tail -n 20 || true

    echo ""
    echo "=== [5] Captura de Traza Estructurada con TF_LOG=INFO ==="
    TF_LOG=INFO TF_LOG_PATH="${ROOT_DIR}/tf_debug.log" terraform validate -no-color
    head -n 25 "${ROOT_DIR}/tf_debug.log"
    rm -f "${ROOT_DIR}/tf_debug.log"
  } | tee "${EVID_DIR}/06_debugging_y_validaciones.txt"

  ok "Evidencias de debugging (console, validaciones defensivas y TF_LOG) registradas."

  evidence_box "FASE 6 — Debugging, Validaciones y Causa Raíz (IL3.3.1 / IL3.3.2)" \
    "GitHub Bitácora     : ${REPO_URL}/blob/main/BITACORA_DEPURACION.md" \
    "GitHub variables.tf : ${REPO_URL}/blob/main/variables.tf" \
    "GitHub precondition : ${REPO_URL}/blob/main/modules/servidor/main.tf" \
    "Evidencia local     : evidencias/06_debugging_y_validaciones.txt"
}

# ------------------------------------------------------------------------------
# FASE 7: ÍTEM II — MODIFICACIÓN EN CALIENTE Y PARAMETRIZACIÓN AVANZADA
# ------------------------------------------------------------------------------
phase_item2() {
  check_aws_credentials "item2"
  banner "FASE 7 — Ítem II: Modificación Parametrizada en Vivo (Escalar a 3 Backends + Regla SG 8080)"

  local extra_policy='[{"nombre":"metrics-8080","descripcion":"Puerto telemetria interno parametrizado en Item II","from_port":8080,"to_port":8080,"protocol":"tcp","cidr_blocks":["10.40.0.0/16"],"ambientes":["dev"]}]'

  {
    echo "=== [1] Plan de Modificación en Caliente (cantidad_backends_override=3 + politicas_seguridad_extra) ==="
    terraform plan -input=false -no-color -var-file=environments/dev.tfvars \
      -var="cantidad_backends_override=3" \
      -var="politicas_seguridad_extra=${extra_policy}"

    echo ""
    echo "=== [2] Aplicación de Mejora en Vivo ==="
    terraform apply -auto-approve -input=false -no-color -var-file=environments/dev.tfvars \
      -var="cantidad_backends_override=3" \
      -var="politicas_seguridad_extra=${extra_policy}"

    echo ""
    echo "=== [3] Output actualizado (resumen_parametrizacion_ambiente) ==="
    terraform output -json resumen_parametrizacion_ambiente | jq .
  } | tee "${EVID_DIR}/07_item2_modificacion_en_vivo.txt"

  local api_url
  api_url="$(terraform output -raw alb_backends_api_url)"
  wait_backend_nodes "${api_url}/health.json" 3 40 10

  {
    echo ""
    echo "=== [4] Verificación Round-Robin con 3 Nodos Backend Docker ==="
    for n in 1 2 3 4 5 6 7 8 9; do
      printf "Petición #%d -> %s\n" "${n}" "$(curl -s "${api_url}/health.json")"
    done

    echo ""
    echo "=== [5] Dry-run de Parametrización de Región Alternativa (us-west-2) en staging ==="
    terraform plan -refresh=false -input=false -no-color -var-file=environments/staging.tfvars -var="aws_region=us-west-2" | tail -n 15
  } | tee -a "${EVID_DIR}/07_item2_modificacion_en_vivo.txt"

  ok "Ítem II validado en vivo: 3 backends balanceando, política de seguridad 8080 aplicada y región parametrizable."

  local sg_api_id
  sg_api_id="$(terraform output -json security_groups_ids | jq -r '.backend')"

  evidence_box "FASE 7 — Ítem II: Modificación Parametrizada en Vivo" \
    "Navegador 3 Backends: ${api_url}  (recargar F5 -> nodos #1, #2 y #3)" \
    "Navegador JSON API  : ${api_url}/health.json" \
    "AWS EC2 (4 running) : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#Instances:" \
    "AWS SG regla 8080   : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#SecurityGroup:groupId=${sg_api_id}" \
    "GitHub módulo SG    : ${REPO_URL}/tree/main/modules/security_group" \
    "Evidencia local     : evidencias/07_item2_modificacion_en_vivo.txt"
}

# ------------------------------------------------------------------------------
# RESUMEN CONSOLIDADO DE EVIDENCIAS (GENERADO AL TERMINAR all / auto)
# ------------------------------------------------------------------------------
write_final_summary() {
  local account_id state_bucket bucket_assets web_url api_url rds_endpoint sg_web_id sg_api_id summary_file
  account_id="$(get_account_id)"
  state_bucket="duoc-caro-flefil-tfstate-${account_id}"
  bucket_assets="$(terraform output -json s3_assets_bucket | jq -r '.bucket_name')"
  web_url="$(terraform output -raw alb_sitio_estatico_url)"
  api_url="$(terraform output -raw alb_backends_api_url)"
  rds_endpoint="$(terraform output -raw rds_endpoint)"
  sg_web_id="$(terraform output -json security_groups_ids | jq -r '.static_web')"
  sg_api_id="$(terraform output -json security_groups_ids | jq -r '.backend')"
  summary_file="${EVID_DIR}/RESUMEN_EVIDENCIAS_EFT.md"

  cat > "${summary_file}" <<EOF
# Resumen de Evidencias en Vivo — EFT AUY1103

- **Fecha ejecución:** $(date -Iseconds)
- **Cuenta AWS:** \`${account_id}\` | **Región:** \`${AWS_REGION_UI}\`
- **Repositorio GitHub:** ${REPO_URL}

## URLs en Vivo (Abrir en Navegador)
- **Sitio Web Estático (Nginx):** ${web_url}
- **JSON de Estado Web:** ${web_url}/status.json
- **Backends Docker (Round-Robin 3 nodos):** ${api_url}
- **JSON de Salud Backends:** ${api_url}/health.json
- **Endpoint RDS MySQL 8.0:** \`${rds_endpoint}\`

## Enlaces Directos a Consola AWS
- **S3 Backend Remoto (\`terraform.tfstate\`):** https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&prefix=eft/dev/
- **S3 Assets (\`manifests/\` y \`assets/\`):** https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${bucket_assets}?region=${AWS_REGION_UI}
- **VPC y Subredes:** https://${AWS_REGION_UI}.console.aws.amazon.com/vpcconsole/home?region=${AWS_REGION_UI}#vpcs:
- **Instancias EC2 (4 activas tras Ítem II):** https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#Instances:
- **Load Balancers:** https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#LoadBalancers:
- **Target Groups (Health Checks):** https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#TargetGroups:
- **Security Group Web (Drift reconciliado):** https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#SecurityGroup:groupId=${sg_web_id}
- **Security Group API (Regla 8080 Ítem II):** https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#SecurityGroup:groupId=${sg_api_id}
- **RDS MySQL 8.0:** https://${AWS_REGION_UI}.console.aws.amazon.com/rds/home?region=${AWS_REGION_UI}#databases:

## Enlaces Directos al Código en GitHub
- **Backend Remoto:** ${REPO_URL}/blob/main/backend.tf
- **Data Sources (6):** ${REPO_URL}/blob/main/data.tf
- **Funciones Internas y Matriz 4 Ambientes:** ${REPO_URL}/blob/main/locals.tf
- **Módulos del Registry + Red:** ${REPO_URL}/blob/main/network.tf
- **Módulos Locales (\`security_group\` y \`servidor\`):** ${REPO_URL}/tree/main/modules
- **Ambientes (\`dev\`, \`qa\`, \`staging\`, \`prod\`):** ${REPO_URL}/tree/main/environments
- **Bitácora de Depuración:** ${REPO_URL}/blob/main/BITACORA_DEPURACION.md
EOF

  evidence_box "RESUMEN CONSOLIDADO DE EVIDENCIAS (INFRAESTRUCTURA ACTIVA)" \
    "Sitio Web Estático  : ${web_url}" \
    "Backends Docker (x3): ${api_url}" \
    "AWS S3 tfstate      : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&prefix=eft/dev/" \
    "AWS S3 Assets       : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${bucket_assets}?region=${AWS_REGION_UI}" \
    "AWS EC2 / ALBs      : https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#Instances:" \
    "AWS RDS MySQL       : https://${AWS_REGION_UI}.console.aws.amazon.com/rds/home?region=${AWS_REGION_UI}#databases:" \
    "GitHub Repositorio  : ${REPO_URL}" \
    "Resumen guardado en : evidencias/RESUMEN_EVIDENCIAS_EFT.md"
}

# ------------------------------------------------------------------------------
# FASE 8: DESTROY CONTROLADO (IL2.1.2)
# ------------------------------------------------------------------------------
phase_destroy() {
  check_aws_credentials "destroy"
  banner "FASE 8 — Desmantelamiento Completo del Ciclo de Vida (terraform destroy)"

  {
    terraform destroy -auto-approve -input=false -no-color -var-file=environments/dev.tfvars
    echo ""
    echo "=== Verificación de State Vacío en Backend Remoto S3 ==="
    terraform state list
  } | tee "${EVID_DIR}/08_terraform_destroy.txt"

  local remaining
  remaining="$(terraform state list | wc -l | tr -d ' ')"
  if [[ "${remaining}" == "0" ]]; then
    ok "Infraestructura destruida al 100% (0 recursos remanentes en el state remoto S3)."
    local account_id state_bucket
    account_id="$(get_account_id)"
    state_bucket="duoc-caro-flefil-tfstate-${account_id}"
    evidence_box "FASE 8 — Desmantelamiento Completo (IL2.1.2)" \
      "AWS EC2 (sin activos): https://${AWS_REGION_UI}.console.aws.amazon.com/ec2/home?region=${AWS_REGION_UI}#Instances:" \
      "AWS RDS (eliminado)  : https://${AWS_REGION_UI}.console.aws.amazon.com/rds/home?region=${AWS_REGION_UI}#databases:" \
      "AWS S3 State vacío   : https://${AWS_REGION_UI}.console.aws.amazon.com/s3/buckets/${state_bucket}?region=${AWS_REGION_UI}&prefix=eft/dev/" \
      "Evidencia local      : evidencias/08_terraform_destroy.txt"
  else
    fail "Aún quedan ${remaining} recursos en el state."
  fi
}

# ------------------------------------------------------------------------------
# DESPACHO DE COMANDOS
# ------------------------------------------------------------------------------
case "${PHASE}" in
  bootstrap) phase_bootstrap ;;
  validate)  phase_validate ;;
  apply)     phase_apply ;;
  test)      phase_test ;;
  drift)     phase_drift ;;
  debug)     phase_debug ;;
  item2)     phase_item2 ;;
  destroy)   phase_destroy ;;
  all|auto)
    if [[ "${PHASE}" == "auto" ]]; then
      AUTO_MODE=true
    fi
    phase_bootstrap; pause_step
    phase_validate;  pause_step
    phase_apply;     pause_step
    phase_test;      pause_step
    phase_drift;     pause_step
    phase_debug;     pause_step
    phase_item2
    banner "DEMOSTRACIÓN EFT COMPLETADA (INFRAESTRUCTURA ACTIVA EN AWS)"
    write_final_summary
    info "La infraestructura permanece desplegada para revisión en consola AWS / navegador."
    info "Cuando finalices la revisión con el docente, ejecuta aparte:"
    echo -e "  ${BOLD}./scripts/demo_eft.sh destroy${NC}"
    ;;
  *)
    echo "Uso: $0 {bootstrap|validate|apply|test|drift|debug|item2|destroy|all|auto} [--auto]"
    exit 1
    ;;
esac
