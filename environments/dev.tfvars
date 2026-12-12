# Ambiente de Desarrollo (dev)
# Perfil automático en locals.tf: 2 backends, t3.micro, db.t3.micro, 2 AZs, SSH activo, sin NAT.

aws_region            = "us-east-1"
environment           = "dev"
empresa               = "duoc"
proyecto              = "caro-flefil"
integrantes           = ["francisco flefil", "javier caro"]
vpc_cidr              = "10.40.0.0/16"
cantidad_zonas        = 2
crear_subred_datos    = true
conservar_datos       = false
snapshot_restauracion = null
