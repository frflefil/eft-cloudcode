# Bitácora de Depuración y Coherencia de Estado — EFT AUY1103

- **Asignatura:** Infraestructura como Código I (`AUY1103`) — Duoc UC
- **Proyecto:** `caro-flefil` (`duoc-caro-flefil-<ambiente>`)
- **Indicadores Cubiertos:** `IE2.3.2` (Corrección de Discrepancias en el State), `IL3.3.1` (Técnicas de Debugging), `IL3.3.2` (Aplicación de Correcciones)

---

## 1. Herramientas y Técnicas de Depuración Utilizadas

| Técnica / Comando | Propósito en el Diagnóstico |
| :--- | :--- |
| `terraform fmt -check -recursive` | Detección temprana de inconsistencias de formato HCL en módulo raíz y módulos locales. |
| `terraform validate` | Validación sintáctica, de referencias entre módulos, tipos de variables y ciclos de dependencias. |
| `terraform console -var-file=...` | Evaluación interactiva en vivo de funciones internas (`cidrsubnet`, `lookup`, `merge`, `format`, `substr`, filtros `for ... if`). |
| `TF_LOG=INFO` / `TF_LOG=DEBUG` + `TF_LOG_PATH` | Trazado detallado de llamadas al proveedor AWS, inicialización de backend S3 y bloqueos `.tflock`. |
| `terraform plan -refresh-only` | Detección segura de *drift* (discrepancias entre AWS y el state remoto) sin aplicar cambios. |
| `terraform state list` / `terraform state show` | Auditoría exacta de recursos y atributos registrados en el archivo `terraform.tfstate` en S3. |

---

## 2. Registro de Incidentes y Decisiones de Diseño (Causa Raíz y Solución)

### Incidente 1 — Ciclo de dependencia en `provider "aws"` (`default_tags`) al leer `data.aws_region.current`
- **Causa raíz:** Al intentar incluir `Region = data.aws_region.current.region` dentro de `local.tags_comunes` (referenciado por `provider "aws" { default_tags { tags = local.tags_comunes } }`), se produce una dependencia circular porque el `data source` requiere primero instanciar el `provider "aws"`.
- **Diagnóstico:** Detectado en revisión de grafo de dependencias y validación de proveedores antes de ejecutar `plan`.
- **Solución aplicada:** Usar `var.aws_region` (valor conocido antes de inicializar el proveedor) dentro de `local.tags_corporativos`, manteniendo `data.aws_region.current` para outputs y trazabilidad post-inicialización.

### Incidente 2 — Desbordamiento de bits (`newbits`) en `cidrsubnet()`
- **Causa raíz:** Pasar `24` en lugar de `8` como `newbits` sobre una VPC `/16` genera `16 + 24 = 40 > 32` bits IPv4.
- **Solución aplicada:** `newbits = 8` con offsets segregados por capa (`+1` públicas, `+11` privadas, `+21` datos) + `validation` defensiva en `var.vpc_cidr` exigiendo prefijo `<= /20`.

### Incidente 3 — Límite de 32 caracteres en AWS ELBv2 (`aws_lb` y `aws_lb_target_group`)
- **Causa raíz:** AWS rechaza nombres mayores a 32 caracteres o terminados en guión (`-`).
- **Solución aplicada:** Construcción defensiva con `format("%s-web-tg", trim(substr(local.prefijo, 0, 32 - length("-web-tg")), "-"))`.

### Incidente 4 — Ambiente `staging` y parametrización flexible sin romper `lookup()`
- **Causa raíz:** En versiones previas (`EP3`), pasar `environment = "staging"` arrojaba fallo de validación o `lookup()` al no existir el perfil en `local.config`.
- **Solución aplicada:** Incorporación completa de `staging` en `variables.tf`, `local.config` y `environments/staging.tfvars`, junto a `coalesce()` para overrides opcionales (`ec2_instance_type_override`, `rds_instance_class_override`, `cantidad_backends_override`, `habilitar_ssh_admin`) y `politicas_seguridad_extra`.

### Incidente 5 — Bloqueo SCP en AWS Academy Learner Lab sobre `s3:GetBucketObjectLockConfiguration` (Incidente Real en Vivo)
- **Error exacto en AWS:**
  ```text
  Error: reading S3 Bucket (duoc-caro-flefil-dev-assets-897457304579) object lock configuration:
  operation error S3: GetObjectLockConfiguration, https response error StatusCode: 403,
  api error AccessDenied: User: arn:aws:sts::897457304579:assumed-role/voclabs/...
  is not authorized to perform: s3:GetBucketObjectLockConfiguration ...
  with an explicit deny in a service control policy: arn:aws:organizations::569473787046:policy/...
  ```
- **Diagnóstico y causa raíz:** Durante el ensayo general en vivo en AWS Academy Learner Lab con el proveedor `hashicorp/aws` `v6.75.0`, la creación del bucket S3 (`CreateBucket`) tuvo éxito, pero el paso inmediato de lectura (`Read`) del recurso `aws_s3_bucket` invoca `s3:GetBucketObjectLockConfiguration`, operación explícitamente denegada por la Service Control Policy (SCP) de AWS Organizations del laboratorio. Adicionalmente, `aws s3api head-bucket` y `get-bucket-location` sí están permitidos.
- **Solución aplicada (en 3 pasos):**
  1. Recuperación puntual del estado mediante `terraform state rm 'module.s3_assets.aws_s3_bucket.this[0]'` (uso legítimo de recuperación tras fallo SCP) y limpieza del bucket huérfano.
  2. Aprovisionamiento idempotente y endurecido (versionamiento + AES256 + Public Access Block) del bucket de assets en `scripts/bootstrap_backend.sh`, descubrimiento en Terraform con `data "aws_s3_bucket" "assets"` y gestión declarativa del ciclo de vida de sus objetos con `aws_s3_object` (`jsonencode`, `md5`, `filemd5`).
  3. Incorporación del 2.º módulo oficial del Terraform Registry **100% compatible con Learner Lab**: `terraform-aws-modules/security-group/aws` (`~> 5.0`) para los Security Groups de los ALBs (`module.alb_sg`), manteniendo además `terraform-aws-modules/vpc/aws` (`~> 6.0`) y los 2 módulos locales (`./modules/security_group` y `./modules/servidor`).

### Incidente 6 — Prevención de bloqueo en `terraform destroy` sobre RDS
- **Causa raíz:** En AWS Academy Learner Lab, `terraform destroy` falla sobre RDS si `deletion_protection = true` o si no se provee `final_snapshot_identifier` cuando `skip_final_snapshot = false`.
- **Solución aplicada:** `deletion_protection = local.es_prod` y sufijo único con `random_id.snapshot_suffix.hex` para `final_snapshot_identifier`, logrando un `destroy` limpio y reproducible en `dev`.

---

## 3. Procedimiento Estándar ante Discrepancias del State (*Drift*) — `IE2.3.2`

1. **Detección:** Ejecutar `terraform plan -refresh-only -var-file=environments/dev.tfvars` para comparar la infraestructura real en AWS con el `terraform.tfstate` almacenado en S3.
2. **Análisis:** Determinar si el cambio manual en consola AWS fue **no autorizado** (debe revertirse) o **legítimo** (debe incorporarse al código HCL).
3. **Resolución:**
   - Si fue cambio no autorizado: ejecutar `terraform apply -var-file=environments/dev.tfvars` para restaurar el estado declarativo.
   - Si fue recurso legítimo creado fuera de IaC: declararlo en `.tf` e incorporarlo con `terraform import` (o bloque `import {}`).
   - **Nunca** usar `terraform state rm` como solución habitual de drift, ya que desvincula el recurso sin eliminarlo en AWS y rompe la trazabilidad IaC.
