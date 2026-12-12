# Ambiente de Pre-Producción (staging) — Incorporado en Ítem II EFT
# Perfil automático en locals.tf: 3 backends, t3.small, db.t3.micro, 2 AZs, S3 versionado, retención 5 días, SSH cerrado.

aws_region            = "us-east-1"
environment           = "staging"
empresa               = "duoc"
proyecto              = "caro-flefil"
integrantes           = ["francisco flefil", "javier caro"]
vpc_cidr              = "10.55.0.0/16"
cantidad_zonas        = 2
crear_subred_datos    = true
conservar_datos       = true
snapshot_restauracion = null

# Ejemplo de política de seguridad parametrizada exclusiva para staging (puerto 8080 interno VPC)
politicas_seguridad_extra = [
  {
    nombre      = "staging-metrics-8080"
    descripcion = "Puerto de telemetria y pruebas de integracion interno en staging"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["10.55.0.0/16"]
    ambientes   = ["staging"]
  }
]
