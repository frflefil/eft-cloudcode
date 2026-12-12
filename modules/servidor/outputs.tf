output "id" {
  description = "Identificador único de la instancia EC2 aprovisionada"
  value       = aws_instance.this.id
}

output "arn" {
  description = "ARN de la instancia EC2 aprovisionada"
  value       = aws_instance.this.arn
}

output "public_ip" {
  description = "Dirección IP pública asignada a la instancia EC2"
  value       = aws_instance.this.public_ip
}

output "private_ip" {
  description = "Dirección IP privada interna dentro de la subred VPC"
  value       = aws_instance.this.private_ip
}

output "instance_type" {
  description = "Tipo de instancia efectivamente aprovisionado"
  value       = aws_instance.this.instance_type
}
