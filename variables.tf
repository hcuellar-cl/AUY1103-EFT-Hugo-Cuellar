# Región de despliegue en AWS
variable "aws_region" {
  type        = string
  description = "Región de AWS donde se aprovisiona la infraestructura."
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "La región debe ser us-east-1 o us-west-2."
  }
}

# Ambiente operativo del despliegue
variable "environment" {
  type        = string
  description = "Ambiente de despliegue de la plataforma (dev, qa o prod)."

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "El ambiente debe ser uno de los valores permitidos: dev, qa o prod."
  }
}

# Nombre de la organización para construcción del prefijo
variable "empresa" {
  type        = string
  description = "Nombre de la empresa utilizado en la convención de nombres."
  default     = "empresa"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.empresa)))
    error_message = "El nombre de empresa debe tener entre 2 y 20 caracteres alfanuméricos, espacios o guiones."
  }
}

# Nombre del proyecto para construcción del prefijo y etiquetado
variable "proyecto" {
  type        = string
  description = "Nombre del proyecto utilizado en la convención de nombres y etiquetas."
  default     = "proyecto"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.proyecto)))
    error_message = "El nombre del proyecto debe tener entre 2 y 20 caracteres alfanuméricos, espacios o guiones."
  }
}

# Lista de responsables de la infraestructura
variable "integrantes" {
  type        = list(string)
  description = "Lista de nombres de los responsables para etiquetado y renderizado del sitio estático."

  validation {
    condition     = length(var.integrantes) >= 1
    error_message = "Debe especificar al menos un integrante en la lista."
  }
}

# Bloque CIDR principal de la red VPC
variable "vpc_cidr" {
  type        = string
  description = "Bloque CIDR principal de la VPC desde el cual se derivan las subredes con cidrsubnet()."
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}/(16|17|18|19|20)$", var.vpc_cidr))
    error_message = "El bloque vpc_cidr debe ser un CIDR IPv4 válido con prefijo entre /16 y /20."
  }
}

# Cantidad de zonas de disponibilidad a utilizar
variable "cantidad_zonas" {
  type        = number
  description = "Cantidad de zonas de disponibilidad sobre las cuales distribuir las subredes."
  default     = 2

  validation {
    condition     = var.cantidad_zonas >= 2 && var.cantidad_zonas <= 3
    error_message = "La variable cantidad_zonas debe ser 2 o 3 para garantizar alta disponibilidad en el ALB."
  }
}

# Control de creación de la capa de subredes de datos y RDS
variable "crear_subred_datos" {
  type        = bool
  description = "Habilita o deshabilita la creación de las subredes de datos y la instancia RDS MySQL."
  default     = true
}

# Control de preservación de snapshot final al destruir en ambiente dev
variable "conservar_datos" {
  type        = bool
  description = "Indica si se debe generar un snapshot final de RDS al destruir la infraestructura en dev."
  default     = false
}

# Identificador de snapshot previo para restaurar la instancia RDS
variable "snapshot_restauracion" {
  type        = string
  description = "Identificador del snapshot de RDS desde el cual restaurar la base de datos (null si es nueva)."
  default     = null
}
