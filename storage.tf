# ==============================================================================
# CAPA DE ALMACENAMIENTO S3 (DATA SOURCE + OBJETOS DECLARATIVOS - IE3.1 / IE5.2)
# ==============================================================================
# Nota de depuración AWS Academy Learner Lab (ver BITACORA_DEPURACION.md):
# La SCP de AWS Organizations del laboratorio deniega explícitamente
# s3:GetBucketObjectLockConfiguration (403 AccessDenied) durante el Read de
# resource "aws_s3_bucket" en el provider AWS v6.x.
# Por ello el bucket endurecido se aprovisiona idempotentemente en
# scripts/bootstrap_backend.sh, se descubre dinámicamente mediante
# data "aws_s3_bucket" y Terraform gestiona el ciclo de vida completo de sus
# objetos mediante aws_s3_object (jsonencode, md5, filemd5).

data "aws_s3_bucket" "assets" {
  region = var.s3_assets_region
  bucket = local.nombre_bucket_assets
}

# Objeto manifiesto generado dinámicamente por ambiente con jsonencode() y md5()
resource "aws_s3_object" "platform_manifest" {
  region       = var.s3_assets_region
  bucket       = data.aws_s3_bucket.assets.id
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
  region       = var.s3_assets_region
  bucket       = data.aws_s3_bucket.assets.id
  key          = format("assets/%s-banner.txt", local.ambiente_normalizado)
  source       = "${path.module}/templates/banner.txt"
  etag         = filemd5("${path.module}/templates/banner.txt")
  content_type = "text/plain"
}
