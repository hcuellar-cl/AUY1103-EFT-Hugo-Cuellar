# Salidas exportadas por el módulo local de seguridad

output "security_group_id" {
  description = "Identificador único del Security Group creado (sg-...)."
  value       = aws_security_group.this.id
}

output "security_group_arn" {
  description = "ARN del Security Group creado."
  value       = aws_security_group.this.arn
}

output "security_group_name" {
  description = "Nombre asignado al Security Group."
  value       = aws_security_group.this.name
}
