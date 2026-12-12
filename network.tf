# ==============================================================================
# RED VPC (MÓDULO REGISTRY) Y SECURITY GROUPS (MÓDULO LOCAL REUTILIZABLE)
# ==============================================================================

# 1. Módulo del Registro Público: VPC oficial de terraform-aws-modules
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = format("%s-vpc", local.prefijo)
  cidr = var.vpc_cidr

  azs              = local.azs_seleccionadas
  public_subnets   = local.subredes_publicas
  private_subnets  = local.subredes_privadas
  database_subnets = local.subredes_datos

  # El DB Subnet Group se administra explícitamente en database.tf con count condicional
  create_database_subnet_group           = false
  create_database_subnet_route_table     = var.crear_subred_datos
  create_database_internet_gateway_route = var.crear_subred_datos && local.es_dev

  # NAT Gateway habilitado según perfil del ambiente en local.config (solo prod)
  enable_nat_gateway     = local.habilitar_nat
  single_nat_gateway     = local.habilitar_nat
  one_nat_gateway_per_az = false

  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = merge(local.tags_comunes, {
    Name = format("%s-vpc", local.prefijo)
  })
}

# 2. Security Groups de los ALBs (2.º Módulo Oficial del Registry + for_each)
module "alb_sg" {
  source   = "terraform-aws-modules/security-group/aws"
  version  = "~> 5.0"
  for_each = local.balanceadores

  name        = format("%s-%s-alb-sg", local.prefijo, each.key)
  description = format("Security Group oficial del Registry para %s", each.value.descripcion)
  vpc_id      = module.vpc.vpc_id

  ingress_with_cidr_blocks = [
    for r in local.reglas_alb_ingress : {
      from_port   = r.from_port
      to_port     = r.to_port
      protocol    = r.protocol
      description = r.descripcion
      cidr_blocks = join(",", r.cidr_blocks)
    }
  ]

  egress_rules = ["all-all"]

  tags = merge(local.tags_comunes, {
    Role = format("ALB-SG-%s", upper(each.key))
  })
}

# 3. Security Group del servidor web estático (reutilizando módulo local + reglas filtradas)
module "static_web_sg" {
  source = "./modules/security_group"

  name        = format("%s-web-ec2-sg", local.prefijo)
  description = "SG para servidor web estatico: HTTP desde ALB web y politicas filtradas por ambiente"
  vpc_id      = module.vpc.vpc_id

  ingress_sg_rules = [
    {
      descripcion     = "HTTP exclusivamente desde el ALB del sitio estatico"
      from_port       = 80
      to_port         = 80
      protocol        = "tcp"
      security_groups = [module.alb_sg["web"].security_group_id]
    }
  ]

  ingress_cidr_rules = [
    for r in local.reglas_ec2_filtradas : {
      descripcion = r.descripcion
      from_port   = r.from_port
      to_port     = r.to_port
      protocol    = r.protocol
      cidr_blocks = r.cidr_blocks
    }
  ]

  tags = merge(local.tags_comunes, {
    Role = "Web-EC2-SG"
  })
}

# 4. Security Group de los backends Docker (reutilizando el mismo módulo local)
module "backend_sg" {
  source = "./modules/security_group"

  name        = format("%s-api-ec2-sg", local.prefijo)
  description = "SG para backends Docker: HTTP desde ALB API y politicas filtradas por ambiente"
  vpc_id      = module.vpc.vpc_id

  ingress_sg_rules = [
    {
      descripcion     = "HTTP exclusivamente desde el ALB de backends API"
      from_port       = 80
      to_port         = 80
      protocol        = "tcp"
      security_groups = [module.alb_sg["api"].security_group_id]
    }
  ]

  ingress_cidr_rules = [
    for r in local.reglas_ec2_filtradas : {
      descripcion = r.descripcion
      from_port   = r.from_port
      to_port     = r.to_port
      protocol    = r.protocol
      cidr_blocks = r.cidr_blocks
    }
  ]

  tags = merge(local.tags_comunes, {
    Role = "API-EC2-SG"
  })
}

# 5. Security Group de RDS MySQL 8.0 (módulo local + acceso condicional en dev)
module "rds_sg" {
  source = "./modules/security_group"

  name        = format("%s-rds-sg", local.prefijo)
  description = "SG para RDS MySQL 3306: trafico desde backends Docker y operador en dev"
  vpc_id      = module.vpc.vpc_id

  ingress_sg_rules = [
    {
      descripcion     = "Acceso MySQL 3306 desde el SG de los servidores backend"
      from_port       = 3306
      to_port         = 3306
      protocol        = "tcp"
      security_groups = [module.backend_sg.id]
    }
  ]

  ingress_cidr_rules = local.es_dev ? [
    {
      descripcion = "Acceso MySQL 3306 directo desde la IP del operador en ambiente dev"
      from_port   = 3306
      to_port     = 3306
      protocol    = "tcp"
      cidr_blocks = [local.cidr_ip_estudiante]
    }
  ] : []

  tags = merge(local.tags_comunes, {
    Role = "RDS-SG"
  })
}
