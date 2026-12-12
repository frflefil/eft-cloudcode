# Guía de Ejecución Práctica y Defensa — EFT AUY1103

Guion paso a paso para ejecutar y demostrar **los 12 indicadores de la rúbrica (100%)** durante la Evaluación Final Transversal (5 horas, individual, AWS Academy Learner Lab).

> **Ejecución automatizada paso a paso (recomendada para la presentación en vivo):**
> - `./scripts/demo_eft.sh all` — ejecuta todo el despliegue y pruebas **con pausas (`ENTER`)** entre fases (NO incluye `destroy`).
> - `./scripts/demo_eft.sh auto` — ejecuta todo el despliegue y pruebas **sin intervención ni pausas** de principio a fin (NO incluye `destroy`).
> - `./scripts/demo_eft.sh destroy` — desmantela toda la infraestructura aparte cuando termines la revisión.
>
> También puedes invocar cada fase individualmente:
> ```bash
> ./scripts/demo_eft.sh bootstrap   # Verifica AWS y crea buckets S3 (tfstate + assets)
> ./scripts/demo_eft.sh validate    # init, fmt, validate y plan de dev/qa/staging/prod
> ./scripts/demo_eft.sh apply       # Despliega dev en AWS
> ./scripts/demo_eft.sh test        # Pruebas en vivo: ALB web, Docker round-robin, S3, State y RDS
> ./scripts/demo_eft.sh drift       # Simula drift en AWS, detecta con refresh-only y corrige
> ./scripts/demo_eft.sh debug       # terraform console, validaciones defensivas y TF_LOG
> ./scripts/demo_eft.sh item2       # Escala a 3 backends + regla SG 8080 + dry-run región us-west-2
> ./scripts/demo_eft.sh destroy     # Desmantela todo limpiamente y verifica state vacío
> ```

---

## Fase 0 — Preparación del Entorno y Clonación (Ítem I)

```bash
# 1. Clonar el repositorio (si estás en máquina limpia del laboratorio)
git clone https://github.com/frflefil/eft-cloudcode.git
cd eft-cloudcode

# 2. Verificar credenciales de AWS Academy Learner Lab
aws sts get-caller-identity

# 3. Verificar versión de Terraform (>= 1.10 para bloqueo nativo S3 con use_lockfile)
terraform version
```

---

## Fase 1 — Backend Remoto S3 y Ciclo de Vida Base (`IE2.3.1`, `IL2.1.1`, `IL2.1.2`)

### 1.1 Crear el bucket S3 de estado remoto (una vez por cuenta AWS)
```bash
./scripts/bootstrap_backend.sh
```
> Crea `duoc-caro-flefil-tfstate-<ACCOUNT_ID>` con **versionamiento**, **cifrado AES256** y **Public Access Block**, y genera `backend/{dev,qa,staging,prod}.hcl`.

### 1.2 Inicializar, formatear y validar
```bash
terraform init -reconfigure -backend-config=backend/dev.hcl
terraform fmt -check -recursive
terraform validate
```
*(Si el docente pide demostrar migración de estado local a remoto: iniciar primero sin backend, aplicar o crear estado local, y luego ejecutar `terraform init -migrate-state -backend-config=backend/dev.hcl`.)*

### 1.3 Planificar y desplegar ambiente `dev`
```bash
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan
```

### 1.4 Verificación operativa en AWS (`IE3.1.1`, `IE3.1.2`)
```bash
# Inspeccionar salidas generadas
terraform output

# Verificar sitio estático y balanceo round-robin de los backends Docker
curl -s "$(terraform output -raw alb_sitio_estatico_url)/status.json"
for i in 1 2 3 4; do
  curl -s "$(terraform output -raw alb_backends_api_url)/health.json"
  echo ""
done

# Verificar objeto subido al bucket S3 (módulo Registry)
BUCKET_ASSETS=$(terraform output -json s3_assets_bucket | jq -r '.bucket_name')
aws s3 ls "s3://${BUCKET_ASSETS}/" --recursive

# Verificar archivo de estado remoto almacenado en el bucket S3 de backend
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
aws s3 ls "s3://duoc-caro-flefil-tfstate-${ACCOUNT_ID}/eft/dev/"

# Inspeccionar recursos registrados en el state
terraform state list
```

---

## Fase 2 — Simulación y Corrección de Discrepancias / Drift (`IE2.3.2` — 10%)

> **Objetivo:** Demostrar detección y reconciliación de drift entre el estado real en AWS y el archivo `terraform.tfstate` en el backend S3.

### 2.1 Provocar una discrepancia controlada en AWS (fuera de Terraform)
```bash
# Agregar una etiqueta o regla manual en AWS sobre el Security Group del sitio estático
SG_WEB_ID=$(terraform output -json security_groups_ids | jq -r '.static_web')
aws ec2 create-tags --resources "${SG_WEB_ID}" --tags Key=ManualDrift,Value=CambioFueraDeIaC
```

### 2.2 Detectar la discrepancia con Terraform
```bash
# 1. Inspeccionar únicamente el drift contra AWS sin modificar recursos reales
terraform plan -refresh-only -var-file=environments/dev.tfvars

# 2. Verificar el plan normal (Terraform detecta el tag no declarado y planifica revertirlo)
terraform plan -var-file=environments/dev.tfvars
```

### 2.3 Corregir la discrepancia (reconciliación declarativa)
```bash
# Aplicar el estado deseado declarado en el código para eliminar el drift
terraform apply -var-file=environments/dev.tfvars -auto-approve

# Confirmar idempotencia (0 to add, 0 to change, 0 to destroy)
terraform plan -var-file=environments/dev.tfvars
```
> **Punto clave para defensa verbal:** Nunca usar `terraform state rm` como mecanismo habitual para resolver drift, porque retira el recurso del control de Terraform sin eliminarlo en AWS (genera recursos huérfanos). La vía correcta es ajustar el código declarativo o reconciliar con `plan` + `apply` (o `terraform import` si se necesita adoptar un recurso existente).

---

## Fase 3 — Técnicas de Debugging y Análisis de Causa Raíz (`IL3.3.1` + `IL3.3.2` — 15%)

### 3.1 Depuración interactiva de funciones con `terraform console`
```bash
terraform console -var-file=environments/dev.tfvars << 'EOF'
local.prefijo
local.subredes_publicas
local.subredes_datos
local.mapa_az_subred_publica
local.reglas_ec2_filtradas
EOF
```

### 3.2 Diagnóstico con logs estructurados (`TF_LOG`)
```bash
TF_LOG=INFO TF_LOG_PATH=tf_debug.log terraform plan -var-file=environments/dev.tfvars
head -n 40 tf_debug.log
rm -f tf_debug.log
```

### 3.3 Demostración de validación defensiva (errores atrapados antes del apply)
```bash
# Caso 1: Ambiente no permitido -> detenido por validation con contains()
terraform plan -var="environment=invalido"

# Caso 2: Precondición de seguridad en prod prohibiendo t3.micro -> detenido por lifecycle.precondition
terraform plan -var-file=environments/prod.tfvars -var="ec2_instance_type_override=t3.micro"

# Caso 3: Prefijo CIDR demasiado pequeño para cidrsubnet(..., 8, ...) -> detenido por validation
terraform plan -var-file=environments/dev.tfvars -var="vpc_cidr=10.40.1.0/24"
```

---

## Fase 4 — Modificación y Mejoras del Script (Ítem II)

### 4.1 Verificar los 4 ambientes parametrizados (`dev`, `qa`, `staging`, `prod`)
```bash
terraform plan -var-file=environments/qa.tfvars
terraform plan -var-file=environments/staging.tfvars
terraform plan -var-file=environments/prod.tfvars
```

### 4.2 Demostrar modificación en vivo sobre `dev` (tamaño de instancia + política de seguridad)
```bash
# Aplicar mejora parametrizada en caliente: escalar réplicas a 3 y abrir puerto 8080 interno en VPC
terraform plan -var-file=environments/dev.tfvars \
  -var="cantidad_backends_override=3" \
  -var='politicas_seguridad_extra=[{"nombre":"metrics-8080","descripcion":"Puerto metricas interno","from_port":8080,"to_port":8080,"protocol":"tcp","cidr_blocks":["10.40.0.0/16"],"ambientes":["dev"]}]'

# Aplicar y verificar el nuevo estado
terraform apply -var-file=environments/dev.tfvars \
  -var="cantidad_backends_override=3" \
  -var='politicas_seguridad_extra=[{"nombre":"metrics-8080","descripcion":"Puerto metricas interno","from_port":8080,"to_port":8080,"protocol":"tcp","cidr_blocks":["10.40.0.0/16"],"ambientes":["dev"]}]'
```

### 4.3 Demostrar parametrización de región AWS (dry-run con `plan`)
```bash
terraform plan -var-file=environments/staging.tfvars -var="aws_region=us-west-2"
```

---

## Fase 5 — Desmantelamiento Controlado del Ciclo de Vida (`IL2.1.2`)

```bash
# Destruir todos los recursos de forma ordenada y sin residuos en Learner Lab
terraform destroy -var-file=environments/dev.tfvars

# Confirmar estado vacío en el backend remoto
terraform state list
```
