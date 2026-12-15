# ==============================================================================
# SALIDAS DEL MÓDULO RAÍZ (PROTEGIDAS CON TRY() PARA RECURSOS CONDICIONALES)
# ==============================================================================

output "prefijo_recursos" {
  description = "Prefijo estandarizado calculado con lower(), format() y replace()."
  value       = local.prefijo
}

output "region_activa" {
  description = "Región de AWS y partición donde se despliega la plataforma."
  value       = format("%s (%s)", var.aws_region, data.aws_partition.current.partition)
}

output "resumen_ambiente" {
  description = "Resumen consolidado de parámetros derivados para el ambiente desplegado."
  value = format(
    "Ambiente: %s | Region: %s | EC2: %s | RDS: %s | Backends: %d | Zonas: %d | NAT: %t | Multi-AZ: %t | Proteccion RDS: %t | Logs: %dd",
    upper(var.environment),
    var.aws_region,
    local.tipo_instancia,
    local.clase_instancia_rds,
    local.cantidad_backends,
    var.cantidad_zonas,
    local.requiere_nat,
    local.rds_multi_az,
    local.rds_deletion_protection,
    local.retencion_logs_dias
  )
}

output "politica_seguridad_resumen" {
  description = "Resumen efectivo de las políticas de seguridad aplicadas al ambiente activo."
  value = {
    alb_ingress_ports         = var.security_policy.alb_ingress_ports
    ssh_habilitado            = local.ssh_habilitado
    allow_operator_rds_access = local.rds_acceso_operador
    enforce_imdsv2            = var.security_policy.enforce_imdsv2
  }
}

output "security_group_ids" {
  description = "Identificadores de todos los Security Groups gestionados mediante ./modules/seguridad."
  value = {
    alb_web     = module.sg_alb_web.security_group_id
    alb_api     = module.sg_alb_api.security_group_id
    ec2_web     = module.sg_ec2_web.security_group_id
    ec2_backend = module.sg_ec2_backend.security_group_id
    rds         = var.crear_subred_datos ? try(module.sg_rds[0].security_group_id, "pendiente") : "deshabilitado"
  }
}

output "nat_gateway_estado" {
  description = "Indica si el NAT Gateway está habilitado (staging y prod) o deshabilitado (dev y qa)."
  value       = local.requiere_nat ? format("NAT habilitado en %s (IP: %s)", var.environment, try(module.vpc.nat_public_ips[0], "asignada al aplicar")) : format("NAT deshabilitado en %s", var.environment)
}

output "mapa_zonas_subredes_publicas" {
  description = "Mapa que asocia cada zona de disponibilidad con su bloque CIDR de subred pública."
  value       = local.mapa_zonas_subredes
}

output "subredes_datos_cidr" {
  description = "Lista de bloques CIDR de las subredes de datos o aviso cuando están deshabilitadas."
  value       = var.crear_subred_datos ? local.subredes_datos : ["Subredes de datos deshabilitadas"]
}

output "alb_static_dns_name" {
  description = "Nombre DNS del Application Load Balancer del sitio web estático."
  value       = aws_lb.static_alb.dns_name
}

output "alb_backend_dns_name" {
  description = "Nombre DNS del Application Load Balancer de los backends Docker."
  value       = aws_lb.backend_alb.dns_name
}

output "backends_desplegados" {
  description = "Mapa con los identificadores, tipo e IPs de los servidores backend Docker."
  value = {
    for idx, srv in module.backends : format("%s-backend-%02d", local.prefijo, idx + 1) => {
      instance_id   = srv.instance_id
      instance_type = srv.instance_type
      private_ip    = srv.private_ip
      public_ip     = srv.public_ip
    }
  }
}

output "rds_endpoint" {
  description = "Endpoint de conexión a la instancia RDS MySQL o aviso si la capa de datos está deshabilitada."
  value       = var.crear_subred_datos ? try(aws_db_instance.mysql[0].endpoint, "pendiente") : format("RDS deshabilitado en %s", var.environment)
}

output "rds_address" {
  description = "Dirección de host de la instancia RDS MySQL."
  value       = var.crear_subred_datos ? try(aws_db_instance.mysql[0].address, "pendiente") : format("RDS deshabilitado en %s", var.environment)
}

output "rds_snapshot_final" {
  description = "Identificador del snapshot final configurado en RDS, o estado si se omite."
  value       = var.crear_subred_datos && !local.skip_final_snapshot ? try(aws_db_instance.mysql[0].final_snapshot_identifier, "pendiente") : format("Snapshot final deshabilitado en %s (skip_final_snapshot = true)", var.environment)
}

output "cloudwatch_log_group_name" {
  description = "Nombre del CloudWatch Log Group creado para la plataforma."
  value       = var.enable_cloudwatch_logs ? try(aws_cloudwatch_log_group.aplicacion[0].name, "pendiente") : "deshabilitado"
}

output "ssm_parameter_names" {
  description = "Nombres de los parámetros operativos publicados en AWS SSM Parameter Store."
  value       = [for k, p in aws_ssm_parameter.config : p.name]
}

output "db_password" {
  description = "Contraseña generada aleatoriamente para la instancia RDS MySQL."
  value       = random_password.db_password.result
  sensitive   = true
}
