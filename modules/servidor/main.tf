# Recurso de instancia EC2 reutilizable con validación de seguridad de red
resource "aws_instance" "this" {
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = var.subnet_id
  key_name      = var.key_name

  # Uso exclusivo de identificadores de Security Group para VPC
  vpc_security_group_ids = var.security_group_ids

  associate_public_ip_address = var.associate_public_ip
  user_data                   = var.user_data
  user_data_replace_on_change = true

  tags = merge(
    var.tags,
    {
      Name = var.nombre
    }
  )

  lifecycle {
    precondition {
      condition     = length(var.security_group_ids) >= 1
      error_message = "El módulo servidor requiere al menos un Security Group asociado."
    }
  }
}
