# ==============================================================================
# DATA SOURCES Y VALIDACIONES DE ENTORNO CLOUD (IE3.1.2)
# ==============================================================================

# 1. AMI oficial más reciente de Ubuntu 24.04 LTS (Canonical) con postcondición
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }

  lifecycle {
    postcondition {
      condition     = self.architecture == "x86_64" && self.state == "available"
      error_message = "Postcondición fallida: La AMI obtenida debe ser x86_64 y estar en estado 'available'."
    }
  }
}

# 2. Zonas de disponibilidad activas en la región configurada
data "aws_availability_zones" "available" {
  state = "available"
}

# 3. Región activa del proveedor AWS
data "aws_region" "current" {}

# 4. Identidad de la cuenta AWS actual (usada para nombres únicos globales S3 y trazabilidad)
data "aws_caller_identity" "current" {}

# 5. IP pública actual del operador para reglas administrativas condicionales
data "http" "mi_ip" {
  url = "https://checkip.amazonaws.com"
}
