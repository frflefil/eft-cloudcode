variable "name" {
  type        = string
  description = "Nombre identificador estandarizado para la etiqueta Name de la instancia EC2"
}

variable "environment" {
  type        = string
  description = "Ambiente de despliegue (dev, qa, staging o prod) para validación de precondiciones"
  default     = "dev"
}

variable "ami_id" {
  type        = string
  description = "ID de la Amazon Machine Image (AMI) validada para la instancia EC2"
}

variable "instance_type" {
  type        = string
  description = "Tipo y tamaño de la instancia EC2"
  default     = "t3.micro"
}

variable "subnet_id" {
  type        = string
  description = "ID de la subred donde se aprovisionará la instancia EC2"
}

variable "vpc_security_group_ids" {
  type        = list(string)
  description = "Lista de IDs de Security Groups asociados a la interfaz de red"
}

variable "associate_public_ip_address" {
  type        = bool
  description = "Indica si se asigna dirección IPv4 pública a la instancia"
  default     = true
}

variable "iam_instance_profile" {
  type        = string
  description = "Nombre del perfil de instancia IAM (ej. LabInstanceProfile en AWS Academy)"
  default     = null
}

variable "user_data" {
  type        = string
  description = "Script de inicialización renderizado mediante templatefile()"
  default     = ""
}

variable "user_data_replace_on_change" {
  type        = bool
  description = "Define si la instancia se reemplaza al cambiar user_data"
  default     = false
}

variable "root_volume_size" {
  type        = number
  description = "Tamaño en GB del volumen raíz encriptado gp3"
  default     = 10
}

variable "tags" {
  type        = map(string)
  description = "Mapa de etiquetas comunes propagadas desde el módulo raíz"
  default     = {}
}
