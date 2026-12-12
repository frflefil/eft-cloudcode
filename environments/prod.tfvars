# Ambiente de Producción Crítica (prod)
# Perfil automático en locals.tf: 4 backends, t3.small, db.t3.small, 3 AZs, NAT Gateway, Multi-AZ, deletion_protection, S3 versionado.

aws_region            = "us-east-1"
environment           = "prod"
empresa               = "duoc"
proyecto              = "caro-flefil"
integrantes           = ["francisco flefil", "javier caro"]
vpc_cidr              = "10.60.0.0/16"
cantidad_zonas        = 3
crear_subred_datos    = true
conservar_datos       = true
snapshot_restauracion = null
