# ==============================================================================
# VARIABLES DE ENTRADA Y VALIDACIONES DECLARATIVAS
# ==============================================================================

variable "aws_region" {
  type        = string
  description = "Región de AWS donde se desplegará la infraestructura (parametrizable por ambiente/contexto)"
  default     = "us-east-1"

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", trimspace(var.aws_region)))
    error_message = "La región AWS debe tener un formato válido (ej. 'us-east-1', 'us-west-2', 'sa-east-1')."
  }
}

variable "environment" {
  type        = string
  description = "Ambiente de despliegue de la plataforma (dev, qa, staging o prod)"
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "staging", "prod"], lower(trimspace(var.environment)))
    error_message = "El ambiente (environment) debe ser estrictamente uno de: 'dev', 'qa', 'staging' o 'prod'."
  }
}

variable "empresa" {
  type        = string
  description = "Nombre identificador de la organización propietaria de la plataforma"
  default     = "duoc"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.empresa)))
    error_message = "El nombre de la empresa debe contener solo letras, números, espacios o guiones (2 a 20 caracteres)."
  }
}

variable "proyecto" {
  type        = string
  description = "Nombre identificador del proyecto de infraestructura"
  default     = "caro-flefil"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.proyecto)))
    error_message = "El nombre del proyecto debe contener solo letras, números, espacios o guiones (2 a 20 caracteres)."
  }
}

variable "integrantes" {
  type        = list(string)
  description = "Lista con los nombres responsables del proyecto"
  default     = ["francisco flefil", "javier caro"]

  validation {
    condition     = length(var.integrantes) >= 1 && alltrue([for nombre in var.integrantes : length(trimspace(nombre)) >= 3])
    error_message = "La lista 'integrantes' debe contener al menos 1 nombre válido de mínimo 3 caracteres."
  }
}

variable "asignatura" {
  type        = string
  description = "Sigla y nombre de la asignatura académica"
  default     = "AUY1103-IaC-I"
}

# ------------------------------------------------------------------------------
# Parametrización de Red (VPC y Subredes)
# ------------------------------------------------------------------------------

variable "vpc_cidr" {
  type        = string
  description = "Bloque CIDR principal de la red VPC (ej. 10.40.0.0/16) desde el cual se derivan subredes con cidrsubnet()"
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && can(cidrnetmask(var.vpc_cidr)) && try(tonumber(split("/", var.vpc_cidr)[1]) <= 20, false)
    error_message = "El parámetro 'vpc_cidr' debe ser un bloque CIDR IPv4 válido con prefijo igual o menor a /20."
  }
}

variable "cantidad_zonas" {
  type        = number
  description = "Cantidad de Zonas de Disponibilidad (AZs) a utilizar (si es null, se toma de local.config según ambiente)"
  default     = null
  nullable    = true

  validation {
    condition     = var.cantidad_zonas == null || (try(var.cantidad_zonas >= 2 && var.cantidad_zonas <= 3 && floor(var.cantidad_zonas) == var.cantidad_zonas, false))
    error_message = "El parámetro 'cantidad_zonas' debe ser null o un número entero entre 2 y 3."
  }
}

variable "crear_subred_datos" {
  type        = bool
  description = "Define si se crean subredes de datos dedicadas para la capa de persistencia RDS"
  default     = true
}

# ------------------------------------------------------------------------------
# Parametrización Flexible de Cómputo y Base de Datos (Ítem II EFT)
# ------------------------------------------------------------------------------

variable "ec2_instance_type_override" {
  type        = string
  description = "Override opcional del tamaño de instancia EC2 (null usa el perfil automático definido en local.config)"
  default     = null
  nullable    = true

  validation {
    condition     = var.ec2_instance_type_override == null || contains(["t2.micro", "t2.small", "t3.micro", "t3.small", "t3.medium"], coalesce(var.ec2_instance_type_override, "t3.micro"))
    error_message = "ec2_instance_type_override debe ser uno de: t2.micro, t2.small, t3.micro, t3.small, t3.medium."
  }
}

variable "rds_instance_class_override" {
  type        = string
  description = "Override opcional del tamaño de instancia RDS MySQL (null usa el perfil automático definido en local.config)"
  default     = null
  nullable    = true

  validation {
    condition     = var.rds_instance_class_override == null || contains(["db.t3.micro", "db.t3.small", "db.t4g.micro", "db.t4g.small"], coalesce(var.rds_instance_class_override, "db.t3.micro"))
    error_message = "rds_instance_class_override debe ser uno de: db.t3.micro, db.t3.small, db.t4g.micro, db.t4g.small."
  }
}

variable "cantidad_backends_override" {
  type        = number
  description = "Override opcional de réplicas EC2 backend Docker (null usa el valor del ambiente en local.config)"
  default     = null
  nullable    = true

  validation {
    condition     = var.cantidad_backends_override == null || try(var.cantidad_backends_override >= 1 && var.cantidad_backends_override <= 6 && floor(var.cantidad_backends_override) == var.cantidad_backends_override, false)
    error_message = "cantidad_backends_override debe ser un entero entre 1 y 6."
  }
}

# ------------------------------------------------------------------------------
# Parametrización de Políticas de Seguridad (Ítem II EFT)
# ------------------------------------------------------------------------------

variable "habilitar_ssh_admin" {
  type        = bool
  description = "Control opcional para habilitar SSH (puerto 22) desde la IP del operador (null = automático: true solo en dev)"
  default     = null
  nullable    = true
}

variable "politicas_seguridad_extra" {
  type = list(object({
    nombre      = string
    descripcion = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
    ambientes   = list(string)
  }))
  description = "Reglas de ingreso adicionales parametrizables para los Security Groups EC2 según ambiente"
  default     = []
}

variable "alb_puertos_permitidos" {
  type        = list(number)
  description = "Lista de puertos públicos permitidos en el Security Group de los Application Load Balancers"
  default     = [80]

  validation {
    condition     = length(var.alb_puertos_permitidos) >= 1 && alltrue([for p in var.alb_puertos_permitidos : p >= 1 && p <= 65535])
    error_message = "alb_puertos_permitidos debe contener al menos un puerto TCP válido entre 1 y 65535."
  }
}

variable "ip_estudiante_override" {
  type        = string
  description = "IP pública opcional de respaldo (sin /32) en caso de ejecutar sin salida HTTP hacia checkip.amazonaws.com"
  default     = null
  nullable    = true
}

# ------------------------------------------------------------------------------
# Parametrización de Base de Datos y Persistencia
# ------------------------------------------------------------------------------

variable "conservar_datos" {
  type        = bool
  description = "En ambiente dev, indica si se debe conservar un snapshot final de RDS al ejecutar terraform destroy"
  default     = false
}

variable "snapshot_restauracion" {
  type        = string
  description = "Identificador del snapshot de RDS desde el cual restaurar la base de datos (null para creación limpia)"
  default     = null
  nullable    = true
}

variable "db_name" {
  type        = string
  description = "Nombre de la base de datos MySQL inicial en RDS"
  default     = "appdb"
}

variable "db_admin_user" {
  type        = string
  description = "Usuario administrador del motor RDS MySQL"
  default     = "admin"
  sensitive   = true
}

variable "iam_instance_profile" {
  type        = string
  description = "Perfil de instancia IAM permitido en AWS Academy Learner Lab"
  default     = "LabInstanceProfile"
}

variable "s3_assets_region" {
  type        = string
  description = "Región AWS donde reside el bucket S3 centralizado de assets (permite desplegar cómputo en cualquier región)"
  default     = "us-east-1"
}
