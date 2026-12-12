# ==============================================================================
# MÓDULO LOCAL REUTILIZABLE: SERVIDOR EC2 (IE3.1.2 + Endurecimiento IMDSv2)
# ==============================================================================

resource "aws_instance" "this" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = var.vpc_security_group_ids
  associate_public_ip_address = var.associate_public_ip_address
  iam_instance_profile        = var.iam_instance_profile
  user_data                   = var.user_data
  user_data_replace_on_change = var.user_data_replace_on_change

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_size
    encrypted   = true
  }

  tags = merge(
    var.tags,
    {
      Name = var.name
    }
  )

  lifecycle {
    precondition {
      condition     = lower(var.environment) != "prod" || var.instance_type != "t3.micro"
      error_message = "Precondición fallida: El ambiente de producción ('prod') exige instancias de mayor capacidad (ej. t3.small) y prohíbe el uso de t3.micro."
    }
  }
}
