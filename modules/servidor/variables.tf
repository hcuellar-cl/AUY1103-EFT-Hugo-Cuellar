# Variables de entrada para el módulo local de instancias EC2

variable "nombre" {
  type        = string
  description = "Nombre identificador asignado a la instancia EC2 en la etiqueta Name."
}

variable "ami_id" {
  type        = string
  description = "Identificador de la imagen AMI utilizada para crear la instancia."
}

variable "instance_type" {
  type        = string
  description = "Tipo y capacidad de cómputo de la instancia EC2."
  default     = "t3.micro"

  validation {
    condition     = can(regex("^(t2|t3|t3a|m6i|c6i)\\.(nano|micro|small|medium|large)$", var.instance_type))
    error_message = "instance_type debe pertenecer a una familia EC2 soportada (t2/t3/t3a/m6i/c6i y tamaño nano..large)."
  }
}

variable "root_volume_size" {
  type        = number
  description = "Tamaño en GiB del volumen raíz EBS gp3 cifrado."
  default     = 20

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 100
    error_message = "root_volume_size debe estar entre 8 y 100 GiB."
  }
}

variable "enforce_imdsv2" {
  type        = bool
  description = "Exige tokens de sesión IMDSv2 en el servicio de metadatos de la instancia."
  default     = true
}

variable "subnet_id" {
  type        = string
  description = "Identificador de la subred VPC donde se aloja la instancia."
}

variable "security_group_ids" {
  type        = list(string)
  description = "Lista de identificadores de grupos de seguridad de VPC asociados a la instancia."
}

variable "associate_public_ip" {
  type        = bool
  description = "Define si la instancia recibe una dirección IPv4 pública al iniciarse."
  default     = true
}

variable "user_data" {
  type        = string
  description = "Script de inicialización ejecutado durante el arranque de la instancia."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Mapa de etiquetas comunes heredadas desde el módulo raíz."
  default     = {}
}

variable "key_name" {
  type        = string
  description = "Nombre del par de llaves SSH configurado en la región para acceso administrativo."
  default     = "vockey"
}
