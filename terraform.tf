# ==============================================================================
# CONFIGURACIÓN DE TERRAFORM Y PROVEEDORES
# ==============================================================================
# Proyecto: Evaluación Final Transversal (EFT) - AUY1103 Infraestructura como Código I
# Proveedores fijados con restricciones pesimistas (~>) para reproducibilidad.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.tags_comunes
  }
}
