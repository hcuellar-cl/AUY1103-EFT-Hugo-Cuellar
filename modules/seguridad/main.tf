# ==============================================================================
# MÓDULO LOCAL: SEGURIDAD (Security Groups Parametrizables y Reutilizables)
# ==============================================================================
# Refactoriza la creación de múltiples Security Groups con reglas dinámicas
# basadas en bloques CIDR o referencias a otros Security Groups de la VPC.

resource "aws_security_group" "this" {
  name        = var.name
  description = var.description
  vpc_id      = var.vpc_id

  dynamic "ingress" {
    for_each = var.ingress_rules
    content {
      description     = ingress.value.description
      from_port       = ingress.value.from_port
      to_port         = ingress.value.to_port
      protocol        = ingress.value.protocol
      cidr_blocks     = length(ingress.value.cidr_blocks) > 0 ? ingress.value.cidr_blocks : null
      security_groups = length(ingress.value.security_groups) > 0 ? ingress.value.security_groups : null
    }
  }

  dynamic "egress" {
    for_each = var.egress_rules
    content {
      description     = egress.value.description
      from_port       = egress.value.from_port
      to_port         = egress.value.to_port
      protocol        = egress.value.protocol
      cidr_blocks     = length(egress.value.cidr_blocks) > 0 ? egress.value.cidr_blocks : null
      security_groups = length(egress.value.security_groups) > 0 ? egress.value.security_groups : null
    }
  }

  tags = merge(
    var.tags,
    {
      Name = var.name
      Tier = var.tier
    }
  )

  lifecycle {
    create_before_destroy = true

    precondition {
      condition = alltrue([
        for r in var.ingress_rules : (length(r.cidr_blocks) > 0 || length(r.security_groups) > 0)
      ])
      error_message = "Cada regla de ingreso en el módulo seguridad debe definir al menos un bloque en cidr_blocks o un ID en security_groups."
    }

    precondition {
      condition = alltrue([
        for r in var.egress_rules : (length(r.cidr_blocks) > 0 || length(r.security_groups) > 0)
      ])
      error_message = "Cada regla de egreso en el módulo seguridad debe definir al menos un destino en cidr_blocks o security_groups."
    }
  }
}
