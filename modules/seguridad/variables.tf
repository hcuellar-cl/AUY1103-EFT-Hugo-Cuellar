# Variables de entrada para el módulo local de grupos de seguridad

variable "name" {
  type        = string
  description = "Nombre del Security Group en AWS."

  validation {
    condition     = length(trimspace(var.name)) >= 3 && length(trimspace(var.name)) <= 255
    error_message = "El nombre del Security Group debe tener entre 3 y 255 caracteres."
  }
}

variable "description" {
  type        = string
  description = "Descripción funcional del propósito del Security Group."
}

variable "vpc_id" {
  type        = string
  description = "Identificador de la VPC donde se crea el Security Group."
}

variable "tier" {
  type        = string
  description = "Capa arquitectónica asociada (edge, compute, data) para etiquetado de gobierno."
  default     = "compute"

  validation {
    condition     = contains(["edge", "compute", "data"], var.tier)
    error_message = "La variable tier debe ser edge, compute o data."
  }
}

variable "ingress_rules" {
  type = list(object({
    description     = string
    from_port       = number
    to_port         = number
    protocol        = string
    cidr_blocks     = optional(list(string), [])
    security_groups = optional(list(string), [])
  }))
  description = "Lista declarativa de reglas de tráfico entrante (CIDR y/o Security Groups de origen)."
  default     = []

  validation {
    condition = alltrue([
      for r in var.ingress_rules :
      r.from_port >= -1 && r.from_port <= 65535 &&
      r.to_port >= -1 && r.to_port <= 65535 &&
      contains(["tcp", "udp", "icmp", "-1"], lower(r.protocol))
    ])
    error_message = "Todas las reglas ingress deben usar puertos válidos (-1..65535) y protocolos permitidos (tcp, udp, icmp, -1)."
  }
}

variable "egress_rules" {
  type = list(object({
    description     = string
    from_port       = number
    to_port         = number
    protocol        = string
    cidr_blocks     = optional(list(string), [])
    security_groups = optional(list(string), [])
  }))
  description = "Lista declarativa de reglas de tráfico saliente."
  default = [
    {
      description = "Salida irrestricta hacia destinos requeridos"
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]

  validation {
    condition = alltrue([
      for r in var.egress_rules :
      r.from_port >= -1 && r.from_port <= 65535 &&
      r.to_port >= -1 && r.to_port <= 65535 &&
      contains(["tcp", "udp", "icmp", "-1"], lower(r.protocol))
    ])
    error_message = "Todas las reglas egress deben usar puertos válidos (-1..65535) y protocolos permitidos (tcp, udp, icmp, -1)."
  }
}

variable "tags" {
  type        = map(string)
  description = "Mapa de etiquetas transversales heredadas desde el módulo raíz."
  default     = {}
}
