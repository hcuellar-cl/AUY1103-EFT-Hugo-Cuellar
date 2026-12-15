# Configuración del bloque principal de Terraform y versiones de proveedores requeridos
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    # Proveedor oficial de AWS fijado a la rama 6.x
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    # Proveedor para generación de contraseñas seguras y sufijos únicos de snapshots
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }

    # Proveedor HTTP para consultar la IP pública del operador en reglas SSH/RDS condicionales
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
  }
}
