# Ambiente de Calidad y Certificación (qa)
# Perfil automático en locals.tf: 3 backends, t3.micro, db.t3.micro, 2 AZs, retención 3 días, snapshot final obligatorio.

aws_region            = "us-east-1"
environment           = "qa"
empresa               = "duoc"
proyecto              = "caro-flefil"
integrantes           = ["francisco flefil", "javier caro"]
vpc_cidr              = "10.50.0.0/16"
cantidad_zonas        = 2
crear_subred_datos    = true
conservar_datos       = true
snapshot_restauracion = null
