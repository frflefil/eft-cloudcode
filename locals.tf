# ==============================================================================
# LOCALS: FUNCIONES INTERNAS, MATRIZ MULTI-AMBIENTE Y CONDICIONALES (IE5.2)
# ==============================================================================

locals {
  # ----------------------------------------------------------------------------
  # 1. FUNCIONES DE CADENA: Normalización, Prefijo Estándar y Nombres <= 32 chars
  # ----------------------------------------------------------------------------
  ambiente_normalizado = lower(trimspace(var.environment))
  empresa_normalizada  = lower(replace(trimspace(var.empresa), " ", "-"))
  proyecto_normalizado = lower(replace(trimspace(var.proyecto), " ", "-"))

  # Prefijo estándar corporativo: empresa-proyecto-ambiente
  prefijo = lower(
    replace(
      format("%s-%s-%s", trimspace(var.empresa), trimspace(var.proyecto), trimspace(var.environment)),
      " ",
      "-"
    )
  )

  # Nombres ELBv2 (ALB / Target Group): garantizan <= 32 caracteres sin guiones finales
  nombre_alb_web = format("%s-web", trim(substr(local.prefijo, 0, 32 - length("-web")), "-"))
  nombre_alb_api = format("%s-api", trim(substr(local.prefijo, 0, 32 - length("-api")), "-"))
  nombre_tg_web  = format("%s-web-tg", trim(substr(local.prefijo, 0, 32 - length("-web-tg")), "-"))
  nombre_tg_api  = format("%s-api-tg", trim(substr(local.prefijo, 0, 32 - length("-api-tg")), "-"))

  # Nombre globalmente único para el bucket S3 de assets (usando account_id desde data source)
  nombre_bucket_assets = lower(
    format("%s-%s-assets-%s", local.empresa_normalizada, local.proyecto_normalizado, data.aws_caller_identity.current.account_id)
  )

  ambiente_upper          = upper(local.ambiente_normalizado)
  integrantes_limpios     = distinct([for i in var.integrantes : trimspace(i)])
  integrantes_formateados = title(join(" - ", local.integrantes_limpios))

  # ----------------------------------------------------------------------------
  # 2. MATRIZ MULTI-AMBIENTE (dev, qa, staging, prod) + OVERRIDES CON coalesce()
  # ----------------------------------------------------------------------------
  es_prod    = local.ambiente_normalizado == "prod"
  es_staging = local.ambiente_normalizado == "staging"
  es_qa      = local.ambiente_normalizado == "qa"
  es_dev     = local.ambiente_normalizado == "dev"

  config = {
    dev = {
      backends          = 2
      instance_type     = "t3.micro"
      db_instance_class = "db.t3.micro"
      az_count          = 2
      backup_retention  = 1
      enable_nat        = false
      s3_versioning     = false
      tier_description  = "Desarrollo y Pruebas"
    }
    qa = {
      backends          = 3
      instance_type     = "t3.micro"
      db_instance_class = "db.t3.micro"
      az_count          = 2
      backup_retention  = 3
      enable_nat        = false
      s3_versioning     = false
      tier_description  = "Calidad y Certificacion"
    }
    staging = {
      backends          = 3
      instance_type     = "t3.small"
      db_instance_class = "db.t3.micro"
      az_count          = 2
      backup_retention  = 5
      enable_nat        = false
      s3_versioning     = true
      tier_description  = "Pre-Produccion y Staging"
    }
    prod = {
      backends          = 4
      instance_type     = "t3.small"
      db_instance_class = "db.t3.small"
      az_count          = 3
      backup_retention  = 7
      enable_nat        = true
      s3_versioning     = true
      tier_description  = "Produccion Critica"
    }
  }

  # Extracción segura con lookup() y overrides opcionales con coalesce()
  config_ambiente = lookup(local.config, local.ambiente_normalizado, local.config["dev"])

  cantidad_backends = tonumber(
    coalesce(var.cantidad_backends_override, lookup(local.config_ambiente, "backends", 2))
  )
  tipo_instancia = tostring(
    coalesce(var.ec2_instance_type_override, lookup(local.config_ambiente, "instance_type", "t3.micro"))
  )
  clase_instancia_rds = tostring(
    coalesce(var.rds_instance_class_override, lookup(local.config_ambiente, "db_instance_class", "db.t3.micro"))
  )
  cantidad_zonas_efectiva = tonumber(
    coalesce(var.cantidad_zonas, lookup(local.config_ambiente, "az_count", 2))
  )
  retencion_backups   = tonumber(lookup(local.config_ambiente, "backup_retention", 1))
  habilitar_nat       = tobool(lookup(local.config_ambiente, "enable_nat", false))
  s3_versioning       = tobool(lookup(local.config_ambiente, "s3_versioning", false))
  descripcion_tier    = tostring(lookup(local.config_ambiente, "tier_description", "Ambiente Estandar"))
  ambientes_definidos = keys(local.config)
  perfiles_definidos  = values(local.config)

  # ----------------------------------------------------------------------------
  # 3. ETIQUETAS CORPORATIVAS CONSOLIDADAS (merge)
  # ----------------------------------------------------------------------------
  tags_obligatorios = {
    Environment = local.ambiente_upper
    Owner       = local.integrantes_formateados
    Project     = local.proyecto_normalizado
    Asignatura  = var.asignatura
  }

  tags_corporativos = {
    Empresa   = local.empresa_normalizada
    Tier      = local.descripcion_tier
    ManagedBy = "Terraform"
    Prefijo   = local.prefijo
    Region    = var.aws_region
  }

  tags_comunes = merge(local.tags_obligatorios, local.tags_corporativos)

  # ----------------------------------------------------------------------------
  # 4. RED DINÁMICA: slice(), cidrsubnet(), concat(), flatten(), zipmap()
  # ----------------------------------------------------------------------------
  azs_seleccionadas = slice(
    data.aws_availability_zones.available.names,
    0,
    local.cantidad_zonas_efectiva
  )

  subredes_publicas = [
    for idx in range(local.cantidad_zonas_efectiva) : cidrsubnet(var.vpc_cidr, 8, idx + 1)
  ]

  subredes_privadas = [
    for idx in range(local.cantidad_zonas_efectiva) : cidrsubnet(var.vpc_cidr, 8, idx + 11)
  ]

  subredes_datos = var.crear_subred_datos ? [
    for idx in range(local.cantidad_zonas_efectiva) : cidrsubnet(var.vpc_cidr, 8, idx + 21)
  ] : []

  todas_las_subredes      = flatten(concat([local.subredes_publicas, local.subredes_privadas], [local.subredes_datos]))
  mapa_az_subred_publica  = zipmap(local.azs_seleccionadas, local.subredes_publicas)
  mascara_red_vpc         = cidrnetmask(var.vpc_cidr)
  gateway_subred_primaria = cidrhost(local.subredes_publicas[0], 1)

  # ----------------------------------------------------------------------------
  # 5. PARÁMETROS CONDICIONALES DE RDS Y POLÍTICAS DE SEGURIDAD PARAMETRIZADAS
  # ----------------------------------------------------------------------------
  rds_multi_az            = local.es_prod ? true : false
  rds_deletion_protection = local.es_prod ? true : false

  # En qa, staging y prod siempre se guarda snapshot final; en dev depende de var.conservar_datos
  rds_skip_final_snapshot = !(local.es_prod || local.es_staging || local.es_qa || var.conservar_datos)
  rds_snapshot_identifier = try(coalesce(var.snapshot_restauracion), null)

  # IP pública del operador con fallback seguro
  ip_estudiante = coalesce(
    var.ip_estudiante_override,
    try(trimspace(data.http.mi_ip.response_body), "127.0.0.1")
  )
  cidr_ip_estudiante = format("%s/32", local.ip_estudiante)

  # Control de SSH administrativo (por defecto activo solo en dev, sobreescribible)
  ssh_admin_activo = coalesce(var.habilitar_ssh_admin, local.es_dev)

  # Catálogo base + reglas extra inyectadas por variable (concat + filtro for ... if)
  catalogo_reglas_ec2_base = concat(
    local.ssh_admin_activo ? [
      {
        nombre      = "ssh-admin-operador"
        descripcion = "Administracion SSH puerto 22 desde la IP publica del operador"
        from_port   = 22
        to_port     = 22
        protocol    = "tcp"
        cidr_blocks = [local.cidr_ip_estudiante]
        ambientes   = ["dev", "qa", "staging", "prod"]
      }
    ] : [],
    [
      {
        nombre      = "http-healthcheck-interno"
        descripcion = "Trafico HTTP interno de diagnostico dentro de la VPC"
        from_port   = 80
        to_port     = 80
        protocol    = "tcp"
        cidr_blocks = [var.vpc_cidr]
        ambientes   = ["dev", "qa", "staging", "prod"]
      }
    ],
    var.politicas_seguridad_extra
  )

  # Filtrado declarativo de reglas aplicables al ambiente activo
  reglas_ec2_filtradas = [
    for regla in local.catalogo_reglas_ec2_base : regla
    if contains(regla.ambientes, local.ambiente_normalizado)
  ]

  # Reglas públicas parametrizadas para los ALBs
  reglas_alb_ingress = [
    for puerto in var.alb_puertos_permitidos : {
      descripcion = format("Acceso publico TCP puerto %d hacia ALB", puerto)
      from_port   = puerto
      to_port     = puerto
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]

  # Mapa de balanceadores para iteración con for_each
  balanceadores = {
    web = {
      nombre_alb  = local.nombre_alb_web
      nombre_tg   = local.nombre_tg_web
      descripcion = "Balanceador publico para el Sitio Web Estatico"
      health_path = "/"
    }
    api = {
      nombre_alb  = local.nombre_alb_api
      nombre_tg   = local.nombre_tg_api
      descripcion = "Balanceador publico para los Backends Docker API"
      health_path = "/"
    }
  }
}
