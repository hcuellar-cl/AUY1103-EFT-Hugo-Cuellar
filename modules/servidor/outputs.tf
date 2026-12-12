# Valores de salida exportados por el módulo local servidor

output "instance_id" {
  description = "Identificador único de la instancia EC2 creada."
  value       = aws_instance.this.id
}

output "instance_arn" {
  description = "ARN de la instancia EC2 creada."
  value       = aws_instance.this.arn
}

output "private_ip" {
  description = "Dirección IPv4 privada asignada a la instancia."
  value       = aws_instance.this.private_ip
}

output "public_ip" {
  description = "Dirección IPv4 pública asignada a la instancia."
  value       = aws_instance.this.public_ip
}

output "instance_type" {
  description = "Tipo de instancia EC2 efectivamente aprovisionado."
  value       = aws_instance.this.instance_type
}

output "availability_zone" {
  description = "Zona de disponibilidad donde reside la instancia EC2."
  value       = aws_instance.this.availability_zone
}
