# ==============================================================================
# CAPA DE PERSISTENCIA: RDS MYSQL 8.0, SNAPSHOTS Y PRECONDICIONES
# ==============================================================================

resource "random_id" "snapshot_suffix" {
  byte_length = 4
}

resource "random_password" "db_password" {
  length           = 16
  special          = false
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Recurso condicional 1: DB Subnet Group en subredes de datos dedicadas
resource "aws_db_subnet_group" "rds_datos" {
  count       = var.crear_subred_datos ? 1 : 0
  name        = format("%s-rds-datos-sng", local.prefijo)
  description = "Subnet Group dedicado en las subredes de datos calculadas"
  subnet_ids  = module.vpc.database_subnets

  tags = merge(local.tags_comunes, {
    Name = format("%s-rds-datos-sng", local.prefijo)
  })
}

# Recurso condicional de respaldo: DB Subnet Group en subredes públicas
resource "aws_db_subnet_group" "rds_publico" {
  count       = var.crear_subred_datos ? 0 : 1
  name        = format("%s-rds-public-sng", local.prefijo)
  description = "Subnet Group en subredes publicas cuando crear_subred_datos es false"
  subnet_ids  = module.vpc.public_subnets

  tags = merge(local.tags_comunes, {
    Name = format("%s-rds-public-sng", local.prefijo)
  })
}

# Recurso condicional 2: Parameter Group optimizado exclusivo para prod
resource "aws_db_parameter_group" "mysql_prod_tuning" {
  count       = local.es_prod ? 1 : 0
  name        = format("%s-mysql80-prod-pg", local.prefijo)
  family      = "mysql8.0"
  description = "Parameter Group dedicado exclusivamente para el ambiente prod"

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"
  }

  tags = merge(local.tags_comunes, {
    Name = format("%s-mysql80-prod-pg", local.prefijo)
  })
}

# Instancia RDS MySQL 8.0 parametrizada por ambiente y con persistencia ante destroy
resource "aws_db_instance" "mysql" {
  identifier             = format("%s-mysql", local.prefijo)
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = local.clase_instancia_rds
  allocated_storage      = 20
  db_name                = local.rds_snapshot_identifier == null ? var.db_name : null
  username               = local.rds_snapshot_identifier == null ? var.db_admin_user : null
  password               = random_password.db_password.result
  db_subnet_group_name   = var.crear_subred_datos ? aws_db_subnet_group.rds_datos[0].name : aws_db_subnet_group.rds_publico[0].name
  parameter_group_name   = local.es_prod ? aws_db_parameter_group.mysql_prod_tuning[0].name : "default.mysql8.0"
  vpc_security_group_ids = [module.rds_sg.id]
  publicly_accessible    = local.es_dev

  # Parámetros derivados por ambiente (lookup + condicionales)
  multi_az                  = local.rds_multi_az
  backup_retention_period   = local.retencion_backups
  deletion_protection       = local.rds_deletion_protection
  skip_final_snapshot       = local.rds_skip_final_snapshot
  final_snapshot_identifier = local.rds_skip_final_snapshot ? null : format("%s-final-snap-%s", local.prefijo, random_id.snapshot_suffix.hex)
  snapshot_identifier       = local.rds_snapshot_identifier

  tags = merge(local.tags_comunes, {
    Name = format("%s-mysql", local.prefijo)
  })

  lifecycle {
    precondition {
      condition     = length(data.aws_availability_zones.available.names) >= local.cantidad_zonas_efectiva
      error_message = "Precondición fallida: La región actual de AWS no cuenta con suficientes AZs para cubrir cantidad_zonas."
    }

    precondition {
      condition     = !local.es_prod || (local.rds_multi_az && local.rds_deletion_protection)
      error_message = "Precondición fallida: En producción ('prod') deben estar activos Multi-AZ y deletion_protection."
    }
  }
}
