output "id" {
  description = "ID del Security Group creado"
  value       = aws_security_group.this.id
}

output "arn" {
  description = "ARN del Security Group creado"
  value       = aws_security_group.this.arn
}

output "name" {
  description = "Nombre del Security Group creado"
  value       = aws_security_group.this.name
}
