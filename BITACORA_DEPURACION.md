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

### Incidente 5 — Prevención de bloqueo en `terraform destroy` sobre S3 y RDS
- **Causa raíz:** En AWS Academy Learner Lab, los buckets S3 no vacíos fallan al destruirse si `force_destroy = false`, y RDS falla si `deletion_protection = true` o si no tiene `final_snapshot_identifier` cuando `skip_final_snapshot = false`.
- **Solución aplicada:** `force_destroy = !local.es_prod` en el módulo `s3_assets`, `deletion_protection = local.es_prod`, y sufijo único con `random_id.snapshot_suffix.hex` para `final_snapshot_identifier`.

---

## 3. Procedimiento Estándar ante Discrepancias del State (*Drift*) — `IE2.3.2`

1. **Detección:** Ejecutar `terraform plan -refresh-only -var-file=environments/dev.tfvars` para comparar la infraestructura real en AWS con el `terraform.tfstate` almacenado en S3.
2. **Análisis:** Determinar si el cambio manual en consola AWS fue **no autorizado** (debe revertirse) o **legítimo** (debe incorporarse al código HCL).
3. **Resolución:**
   - Si fue cambio no autorizado: ejecutar `terraform apply -var-file=environments/dev.tfvars` para restaurar el estado declarativo.
   - Si fue recurso legítimo creado fuera de IaC: declararlo en `.tf` e incorporarlo con `terraform import` (o bloque `import {}`).
   - **Nunca** usar `terraform state rm` como solución habitual de drift, ya que desvincula el recurso sin eliminarlo en AWS y rompe la trazabilidad IaC.
