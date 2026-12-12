# Evaluación Final Transversal (EFT) — AUY1103 Infraestructura como Código I

Proyecto Terraform multi-ambiente en **AWS** (`caro-flefil`) estructurado y validado para cubrir el **100% de los 12 indicadores de la rúbrica EFT** (Ítem I + Ítem II).

---

## 1. Arquitectura Desplegada

La infraestructura implementa una plataforma web completa de 4 capas en AWS, 100% declarativa, modular y parametrizable para **4 ambientes** (`dev`, `qa`, `staging`, `prod`):

1. **Red (Módulo oficial del Terraform Registry):** `terraform-aws-modules/vpc/aws` (`~> 6.0`, resuelto en `6.9.0`) con subredes públicas, privadas y de datos calculadas dinámicamente con `cidrsubnet()` y NAT Gateway condicional.
2. **Seguridad (2.º Módulo oficial del Registry + Módulo local reutilizable):**
   - `terraform-aws-modules/security-group/aws` (`~> 5.0`, resuelto en `5.3.1`) para los Security Groups de los ALBs (`alb_sg["web"]`, `alb_sg["api"]`) con `for_each`.
   - Módulo local `./modules/security_group` reutilizado en `static_web_sg`, `backend_sg` y `rds_sg` con bloques `dynamic` y reglas filtradas por ambiente (`for ... if contains(...)`) más políticas extra inyectables vía variable.
3. **Cómputo y Balanceo (`./modules/servidor` + ALBs con `for_each`):**
   - 2 Application Load Balancers (`web` y `api`) con Target Groups y Health Checks HTTP.
   - 1 servidor Web Estático (Nginx + `status.json`) y `N` réplicas Backend Docker (`count` parametrizado por ambiente y sobreescribible) con IMDSv2 obligatorio y volumen `gp3` cifrado.
4. **Almacenamiento S3 (`data "aws_s3_bucket"` + `aws_s3_object`):** Bucket endurecido (versionamiento, AES256, Public Access Block) aprovisionado idempotentemente en `scripts/bootstrap_backend.sh` (sorteando la SCP `s3:GetBucketObjectLockConfiguration` de AWS Academy Learner Lab), con objetos manifiesto y banner gestionados declarativamente vía `jsonencode()`, `md5()` y `filemd5()`.
5. **Persistencia (RDS MySQL 8.0):** Instancia administrada con contraseña aleatoria (`random_password`), DB Subnet Group condicional, Parameter Group exclusivo de `prod`, Multi-AZ/deletion protection condicionales y estrategia de snapshot final / restauración.
6. **Backend Remoto S3 (`backend.tf` + `backend/*.hcl`):** Estado remoto cifrado, versionado y con bloqueo nativo (`use_lockfile = true`, Terraform `>= 1.10`) aislado por ambiente (`eft/<env>/terraform.tfstate`).

---

## 2. Matriz Multi-Ambiente Validada (`terraform plan`)

| Parámetro | `dev` | `qa` | `staging` | `prod` |
| :--- | :---: | :---: | :---: | :---: |
| **Archivo `.tfvars`** | `environments/dev.tfvars` | `environments/qa.tfvars` | `environments/staging.tfvars` | `environments/prod.tfvars` |
| **CIDR VPC** | `10.40.0.0/16` | `10.50.0.0/16` | `10.55.0.0/16` | `10.60.0.0/16` |
| **Zonas de Disponibilidad** | 2 | 2 | 2 | 3 |
| **Réplicas Backend Docker** | 2 | 3 | 3 | 4 |
| **Instancia EC2** | `t3.micro` | `t3.micro` | `t3.small` | `t3.small` |
| **Instancia RDS MySQL** | `db.t3.micro` | `db.t3.micro` | `db.t3.micro` | `db.t3.small` |
| **NAT Gateway** | No | No | No | Sí (1) |
| **S3 Versioning** | No | No | Sí | Sí |
| **RDS Multi-AZ / Deletion Prot.** | No / No | No / No | No / No | Sí / Sí |
| **Retención Backups RDS** | 1 día | 3 días | 5 días | 7 días |
| **SSH Operador (puerto 22)** | Habilitado | Cerrado | Cerrado | Cerrado |
| **Recursos planificados (`plan`)** | **50** | **52** | **52** | **62** |

> Todos los parámetros de tamaño (`ec2_instance_type_override`, `rds_instance_class_override`, `cantidad_backends_override`), región (`aws_region`) y políticas de seguridad (`habilitar_ssh_admin`, `politicas_seguridad_extra`, `alb_puertos_permitidos`) pueden ajustarse sin editar el código fuente (Ítem II).

---

## 3. Cobertura de los 12 Indicadores de la Rúbrica EFT (100%)

| Indicador | Peso | Implementación en este Repositorio |
| :--- | :---: | :--- |
| **IL2.1.1** Comandos clave | 7% | Flujo completo documentado en `GUIA_EJECUCION_EFT.md`: `init`, `fmt`, `validate`, `plan`, `apply`, `output`, `state`, `destroy`. |
| **IL2.1.2** Ciclo de vida completo | 8% | Creación, actualización en caliente (Ítem II), idempotencia (`0 to change`) y destrucción limpia sin residuos (`force_destroy = !local.es_prod`). |
| **IE2.3.1** Backend remoto | 10% | `backend.tf` (`encrypt = true`, `use_lockfile = true`), `backend/*.hcl` y `scripts/bootstrap_backend.sh`. |
| **IE2.3.2** Corrección de discrepancias | 10% | Procedimiento práctico de simulación y reconciliación de *drift* (`plan -refresh-only` + `apply`) en `GUIA_EJECUCION_EFT.md` y `BITACORA_DEPURACION.md`. |
| **IE3.1.1** Diversidad de recursos AWS | 10% | VPC, Subredes, IGW/NAT, SGs, 2 ALBs, Target Groups, EC2 Nginx, EC2 Docker, S3 Bucket + Objects, RDS MySQL 8.0. |
| **IE3.1.2** Modularidad y Data Sources | 10% | 6 `data` sources (`aws_ami` con `postcondition`, `aws_availability_zones`, `aws_region`, `aws_caller_identity`, `aws_s3_bucket`, `http`) + separación por capas (`network.tf`, `compute.tf`, `storage.tf`, `database.tf`). |
| **IL3.3.1** Técnicas de debugging | 7% | Uso de `terraform validate`, `terraform console`, `TF_LOG`, `terraform state`, `validation` y `precondition`/`postcondition`. |
| **IL3.3.2** Aplicación de correcciones | 8% | 6 incidentes documentados con causa raíz y prevención defensiva en `BITACORA_DEPURACION.md` (incluyendo resolución real de SCP Learner Lab + análisis en `gemma2:2b` local). |
| **IL4.1.1** Selección módulos Registry | 7% | Módulos verificados y mantenidos por `terraform-aws-modules` (`vpc` `~> 6.0` y `security-group` `~> 5.0`), elegidos por compatibilidad con AWS provider `~> 6.0` y AWS Academy Learner Lab, auditoría de seguridad, documentación y mantenimiento activo. |
| **IL4.1.2** Integración de módulos | 8% | 2 módulos del Registry (`vpc`, `alb_sg`) + 2 módulos locales reutilizables (`./modules/security_group`, `./modules/servidor`). |
| **IE5.2.1** Funciones internas | 7% | `cidrsubnet`, `cidrnetmask`, `cidrhost`, `lookup`, `coalesce`, `try`, `can`, `merge`, `concat`, `flatten`, `slice`, `zipmap`, `format`, `substr`, `trim`, `lower`, `upper`, `title`, `join`, `distinct`, `templatefile`, `jsonencode`, `md5`, `filemd5`. |
| **IE5.2.2** Legibilidad y manipulación | 8% | `locals.tf` estructurado en 5 bloques lógicos, variables validadas en `variables.tf` y outputs consolidados en `outputs.tf`. |

---

## 4. Estructura del Proyecto

```text
eft-cloudcode/
├── terraform.tf                 # Versiones de Terraform y proveedores (aws, random, http)
├── backend.tf                   # Configuración parcial de backend remoto S3 + use_lockfile
├── data.tf                      # 5 data sources + postcondition de AMI
├── variables.tf                 # Variables tipadas con bloques validation
├── locals.tf                    # Matriz 4 ambientes, funciones internas y filtros
├── network.tf                   # Módulo Registry VPC + 5 instancias de ./modules/security_group
├── compute.tf                   # ALBs (for_each) + EC2 estático y backends Docker (./modules/servidor)
├── storage.tf                   # Módulo Registry S3 Bucket + objetos manifiesto/banner
├── database.tf                  # RDS MySQL 8.0 + recursos condicionales + preconditions
├── outputs.tf                   # Salidas operativas y resumen de parametrización
├── backend/                     # Configuraciones parciales del state S3 por ambiente (.hcl)
├── environments/                # dev.tfvars, qa.tfvars, staging.tfvars, prod.tfvars
├── modules/
│   ├── security_group/          # Módulo local reutilizable de Security Groups (Ítem II)
│   └── servidor/                # Módulo local reutilizable de instancias EC2 endurecidas
├── templates/                   # Plantillas user_data (.tftpl) y banner.txt
├── scripts/
│   └── bootstrap_backend.sh     # Bootstrap idempotente del bucket S3 de estado remoto
├── GUIA_EJECUCION_EFT.md        # Guion práctico paso a paso para el laboratorio
└── BITACORA_DEPURACION.md       # Registro técnico de debugging y gestión de drift
```

---

## 5. Inicio Rápido (AWS Academy Learner Lab)

```bash
# 1. Crear bucket S3 del backend remoto y generar backend/*.hcl
./scripts/bootstrap_backend.sh

# 2. Inicializar Terraform apuntando al backend S3 de dev
terraform init -reconfigure -backend-config=backend/dev.hcl

# 3. Validar formato y sintaxis
terraform fmt -check -recursive
terraform validate

# 4. Planificar y aplicar dev
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan
```

Para la demostración completa de **drift**, **debugging**, **modificaciones del Ítem II** y **destrucción controlada**, seguir [GUIA_EJECUCION_EFT.md](GUIA_EJECUCION_EFT.md).
