# Valores de salida exportados por el módulo local servidor
output "instance_id" {
  description = "Identificador único de la instancia EC2 creada."
  value       = aws_instance.this.id
}

output "private_ip" {
  description = "Dirección IPv4 privada asignada a la instancia."
  value       = aws_instance.this.private_ip
}

output "public_ip" {
  description = "Dirección IPv4 pública asignada a la instancia."
  value       = aws_instance.this.public_ip
}
