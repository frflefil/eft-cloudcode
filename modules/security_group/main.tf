# ==============================================================================
# MÓDULO LOCAL REUTILIZABLE: SECURITY GROUP (Ítem II EFT + IE3.1.2)
# ==============================================================================
# Refactoriza múltiples Security Groups en un componente parametrizable que
# soporta reglas por bloque CIDR y reglas SG-a-SG mediante bloques dynamic.

resource "aws_security_group" "this" {
  name        = var.name
  description = var.description
  vpc_id      = var.vpc_id

  dynamic "ingress" {
    for_each = var.ingress_cidr_rules
    content {
      description = ingress.value.descripcion
      from_port   = ingress.value.from_port
      to_port     = ingress.value.to_port
      protocol    = ingress.value.protocol
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  dynamic "ingress" {
    for_each = var.ingress_sg_rules
    content {
      description     = ingress.value.descripcion
      from_port       = ingress.value.from_port
      to_port         = ingress.value.to_port
      protocol        = ingress.value.protocol
      security_groups = ingress.value.security_groups
    }
  }

  dynamic "egress" {
    for_each = var.egress_rules
    content {
      description = egress.value.descripcion
      from_port   = egress.value.from_port
      to_port     = egress.value.to_port
      protocol    = egress.value.protocol
      cidr_blocks = egress.value.cidr_blocks
    }
  }

  tags = merge(
    var.tags,
    {
      Name = var.name
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}
