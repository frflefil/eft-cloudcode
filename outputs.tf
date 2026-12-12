# ==============================================================================
# OUTPUTS DE VALIDACIÓN OPERATIVA Y TRAZABILIDAD
# ==============================================================================

output "prefijo_estandarizado" {
  description = "Prefijo único calculado mediante lower(), format() y replace()"
  value       = local.prefijo
}

output "cuenta_aws_y_region" {
  description = "Cuenta AWS y región efectivas detectadas mediante data sources"
  value = {
    account_id = data.aws_caller_identity.current.account_id
    region     = data.aws_region.current.region
    ami_ubuntu = data.aws_ami.ubuntu.id
  }
}

output "etiquetas_comunes" {
  description = "Mapa consolidado de etiquetas corporativas generadas con merge(), upper(), title() y join()"
  value       = local.tags_comunes
}

output "resumen_parametrizacion_ambiente" {
  description = "Valores derivados dinámicamente para el ambiente activo desde local.config, overrides y condiciones"
  value = {
    ambiente                = local.ambiente_upper
    ambientes_soportados    = local.ambientes_definidos
    cantidad_backends       = local.cantidad_backends
    tipo_instancia_ec2      = local.tipo_instancia
    clase_instancia_rds     = local.clase_instancia_rds
    zonas_disponibilidad    = local.azs_seleccionadas
    subredes_publicas       = local.subredes_publicas
    subredes_privadas       = local.subredes_privadas
    subredes_datos          = local.subredes_datos
    s3_versioning_activo    = local.s3_versioning
    rds_multi_az            = local.rds_multi_az
    rds_retencion_backups   = local.retencion_backups
    rds_deletion_protection = local.rds_deletion_protection
    rds_skip_final_snapshot = local.rds_skip_final_snapshot
    reglas_ec2_activas      = [for r in local.reglas_ec2_filtradas : r.nombre]
  }
}

output "security_groups_ids" {
  description = "IDs de los Security Groups (módulo Registry terraform-aws-modules/security-group + módulo local)"
  value = {
    alb_web    = module.alb_sg["web"].security_group_id
    alb_api    = module.alb_sg["api"].security_group_id
    static_web = module.static_web_sg.id
    backend    = module.backend_sg.id
    rds        = module.rds_sg.id
  }
}

output "nat_gateway_estado" {
  description = "Estado condicional del NAT Gateway según el ambiente"
  value       = local.habilitar_nat ? format("NAT Gateway HABILITADO en %s (IDs: %s)", local.ambiente_upper, join(", ", try(module.vpc.natgw_ids, ["pendiente-apply"]))) : format("NAT deshabilitado en %s", local.ambiente_normalizado)
}

output "subredes_datos_estado" {
  description = "Estado condicional de las subredes de datos y su DB Subnet Group"
  value       = var.crear_subred_datos ? format("Subredes de datos HABILITADAS (%s) en Subnet Group: %s", join(", ", local.subredes_datos), try(aws_db_subnet_group.rds_datos[0].name, "n/a")) : format("Subredes de datos deshabilitadas en %s (usando subredes publicas)", local.ambiente_normalizado)
}

output "regla_administracion_ssh_estado" {
  description = "Estado condicional de la regla SSH puerto 22 desde la IP del operador"
  value       = local.ssh_admin_activo ? format("Regla SSH (puerto 22) HABILITADA en %s para %s", local.ambiente_upper, local.cidr_ip_estudiante) : format("Regla SSH (puerto 22) DESHABILITADA por seguridad en %s", local.ambiente_upper)
}

output "alb_sitio_estatico_url" {
  description = "URL HTTP pública del Application Load Balancer del sitio estático"
  value       = format("http://%s", aws_lb.this["web"].dns_name)
}

output "alb_backends_api_url" {
  description = "URL HTTP pública del Application Load Balancer de los backends Docker"
  value       = format("http://%s", aws_lb.this["api"].dns_name)
}

output "s3_assets_bucket" {
  description = "Información del bucket S3 de activos descubierto vía data source y objetos gestionados por Terraform"
  value = {
    bucket_name  = data.aws_s3_bucket.assets.id
    bucket_arn   = data.aws_s3_bucket.assets.arn
    manifest_key = aws_s3_object.platform_manifest.key
    banner_key   = aws_s3_object.banner_institucional.key
  }
}

output "servidor_estatico_id" {
  description = "ID de la instancia EC2 del servidor web estático"
  value       = module.servidor_estatico.id
}

output "backends_docker_ids" {
  description = "Lista de IDs de las instancias EC2 de backend Docker creadas iterativamente"
  value       = module.servidor_backend[*].id
}

output "rds_endpoint" {
  description = "Endpoint de conexión de la instancia RDS MySQL 8.0"
  value       = aws_db_instance.mysql.endpoint
}

output "rds_password" {
  description = "Contraseña autogenerada del administrador de RDS MySQL (protegida como sensitive)"
  value       = random_password.db_password.result
  sensitive   = true
}

output "rds_snapshot_final" {
  description = "Identificador del snapshot final de RDS cuando se conserva el dato"
  value       = local.rds_skip_final_snapshot ? null : aws_db_instance.mysql.final_snapshot_identifier
}
