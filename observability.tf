# ==============================================================================
# NUEVOS OBJETOS — OBSERVABILIDAD (CLOUDWATCH LOGS) Y CONFIGURACIÓN (SSM)
# ==============================================================================

# Grupo de logs centralizado con retención diferenciada por ambiente (7/14/30/90 días)
resource "aws_cloudwatch_log_group" "aplicacion" {
  count = var.enable_cloudwatch_logs ? 1 : 0

  name              = "/auy1103/${local.prefijo}/aplicacion"
  retention_in_days = local.retencion_logs_dias

  tags = merge(
    local.tags_comunes,
    {
      Name = "${local.prefijo}-logs"
    }
  )
}

# Catálogo de parámetros operativos publicados en AWS Systems Manager Parameter Store
locals {
  parametros_ssm = var.enable_ssm_parameters ? {
    environment  = var.environment
    region       = var.aws_region
    alb_web_dns  = aws_lb.static_alb.dns_name
    alb_api_dns  = aws_lb.backend_alb.dns_name
    resumen_json = local.resumen_operativo_json
  } : {}
}

resource "aws_ssm_parameter" "config" {
  for_each = local.parametros_ssm

  name        = format("/auy1103/%s/%s", local.prefijo, each.key)
  description = format("Parametro operativo %s para la plataforma %s", each.key, local.prefijo)
  type        = "String"
  value       = each.value
  overwrite   = true

  tags = merge(
    local.tags_comunes,
    {
      Name = format("%s-ssm-%s", local.prefijo, each.key)
    }
  )
}
