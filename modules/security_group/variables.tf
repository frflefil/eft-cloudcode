variable "name" {
  type        = string
  description = "Nombre estandarizado del Security Group"
}

variable "description" {
  type        = string
  description = "Descripción funcional del Security Group"
}

variable "vpc_id" {
  type        = string
  description = "ID de la VPC donde se crea el Security Group"
}

variable "ingress_cidr_rules" {
  type = list(object({
    descripcion = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
  }))
  description = "Lista de reglas de ingreso basadas en bloques CIDR"
  default     = []
}

variable "ingress_sg_rules" {
  type = list(object({
    descripcion     = string
    from_port       = number
    to_port         = number
    protocol        = string
    security_groups = list(string)
  }))
  description = "Lista de reglas de ingreso basadas en Security Groups origen"
  default     = []
}

variable "egress_rules" {
  type = list(object({
    descripcion = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
  }))
  description = "Lista de reglas de egreso del Security Group"
  default = [
    {
      descripcion = "Salida general permitida"
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]
}

variable "tags" {
  type        = map(string)
  description = "Etiquetas comunes propagadas desde el módulo raíz"
  default     = {}
}
