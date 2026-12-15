# ==============================================================================
# FUENTES DE DATOS (DATA SOURCES) — Consulta Dinámica de Recursos Existentes
# ==============================================================================

# Zonas de disponibilidad activas en la región parametrizada.
# Excluye dinámicamente us-east-1e únicamente cuando se despliega en us-east-1
# (incompatibilidad conocida de esa zona con familias t3 en AWS Academy).
data "aws_availability_zones" "available" {
  state         = "available"
  exclude_names = var.aws_region == "us-east-1" ? ["us-east-1e"] : []
}

# Metadatos de la región, cuenta y partición activas
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

# Imagen AMI oficial más reciente de Ubuntu 24.04 LTS en la región activa
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  lifecycle {
    postcondition {
      condition     = self.architecture == "x86_64"
      error_message = "La AMI resuelta debe poseer arquitectura x86_64 compatible con las familias EC2 seleccionadas."
    }
  }
}

# Dirección IP pública actual del operador para reglas administrativas /32
data "http" "mi_ip" {
  url = "https://checkip.amazonaws.com"
}
