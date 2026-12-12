# ==============================================================================
# CAPA DE ALMACENAMIENTO S3 (2.º MÓDULO VERIFICADO DEL REGISTRY - IL4.1 / IE3.1)
# ==============================================================================
# Utiliza el módulo oficial terraform-aws-modules/s3-bucket/aws para provisionar
# un bucket de activos estáticos y manifiestos con encriptación SSE-S3, bloqueo
# total de acceso público y versionamiento condicional según ambiente.

module "s3_assets" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "~> 5.0"

  bucket        = local.nombre_bucket_assets
  force_destroy = !local.es_prod

  # Bloqueo estricto de acceso público (mínimo privilegio)
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  # Versionamiento automático en staging y prod
  versioning = {
    enabled = local.s3_versioning
  }

  # Cifrado en reposo por defecto (AES256)
  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  tags = merge(local.tags_comunes, {
    Name = local.nombre_bucket_assets
    Role = "Almacenamiento-Assets"
  })
}

# Objeto manifiesto generado dinámicamente con jsonencode() y md5()
resource "aws_s3_object" "platform_manifest" {
  bucket       = module.s3_assets.s3_bucket_id
  key          = format("manifests/%s-platform.json", local.ambiente_normalizado)
  content_type = "application/json"

  content = jsonencode({
    project       = local.prefijo
    environment   = local.ambiente_upper
    region        = var.aws_region
    vpc_cidr      = var.vpc_cidr
    azs           = local.azs_seleccionadas
    instance_type = local.tipo_instancia
    rds_class     = local.clase_instancia_rds
    backends      = local.cantidad_backends
    owners        = local.integrantes_limpios
  })

  etag = md5(jsonencode({
    project       = local.prefijo
    environment   = local.ambiente_upper
    region        = var.aws_region
    vpc_cidr      = var.vpc_cidr
    azs           = local.azs_seleccionadas
    instance_type = local.tipo_instancia
    rds_class     = local.clase_instancia_rds
    backends      = local.cantidad_backends
    owners        = local.integrantes_limpios
  }))
}

# Banner institucional sincronizado desde archivo local con filemd5()
resource "aws_s3_object" "banner_institucional" {
  bucket       = module.s3_assets.s3_bucket_id
  key          = "assets/banner.txt"
  source       = "${path.module}/templates/banner.txt"
  etag         = filemd5("${path.module}/templates/banner.txt")
  content_type = "text/plain"
}
