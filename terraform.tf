# Configuración del bloque principal de Terraform y versión de proveedores requeridos
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    # Proveedor oficial de AWS con versión fijada a la rama 6.x
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    # Proveedor para la generación de contraseñas aleatorias y sufijos únicos de snapshots
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }

    # Proveedor para consultar la dirección IP pública actual mediante petición HTTP
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
  }
}

# Configuración del proveedor AWS con aplicación automática de etiquetas transversales
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.tags_comunes
  }
}
