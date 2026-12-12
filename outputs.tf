# Definición de valores de salida adaptados con expresiones condicionales por ambiente

# Prefijo estandarizado generado para la plataforma
output "prefijo_recursos" {
  description = "Prefijo estandarizado calculado con lower(), format() y replace()."
  value       = local.prefijo
}

# Resumen de parametrización aplicada al ambiente activo
output "resumen_ambiente" {
  description = "Resumen de parámetros derivados para el ambiente desplegado."
  value = format(
    "Ambiente: %s | Instancia: %s | Backends: %d | Zonas: %d | Multi-AZ: %t | Proteccion RDS: %t",
    upper(var.environment),
    local.tipo_instancia,
    local.cantidad_backends,
    var.cantidad_zonas,
    local.rds_multi_az,
    local.rds_deletion_protection
  )
}

# Estado condicional del NAT Gateway según el ambiente
output "nat_gateway_estado" {
  description = "Indica si el NAT Gateway se encuentra habilitado o deshabilitado según el ambiente."
  value       = local.es_prod ? format("NAT habilitado en %s (IP: %s)", var.environment, try(module.vpc.nat_public_ips[0], "asignada al aplicar")) : format("NAT deshabilitado en %s", var.environment)
}

# Mapa de zonas de disponibilidad y subredes públicas calculadas
output "mapa_zonas_subredes_publicas" {
  description = "Mapa que asocia cada zona de disponibilidad con su bloque CIDR de subred pública."
  value       = local.mapa_zonas_subredes
}

# Subredes de datos condicionales
output "subredes_datos_cidr" {
  description = "Lista de bloques CIDR de las subredes de datos o mensaje cuando están deshabilitadas."
  value       = var.crear_subred_datos ? local.subredes_datos : ["Subredes de datos deshabilitadas"]
}

# DNS público del Application Load Balancer del sitio estático (${prefijo}-web)
output "alb_static_dns_name" {
  description = "Nombre DNS del balanceador de carga del sitio web estático."
  value       = aws_lb.static_alb.dns_name
}

# DNS público del Application Load Balancer de los backends Docker (${prefijo}-api)
output "alb_backend_dns_name" {
  description = "Nombre DNS del balanceador de carga de los backends Docker."
  value       = aws_lb.backend_alb.dns_name
}

# Identificadores y direcciones de las instancias backend generadas
output "backends_desplegados" {
  description = "Mapa con los identificadores e IPs de los servidores backend Docker."
  value = {
    for idx, srv in module.backends : format("%s-backend-%02d", local.prefijo, idx + 1) => {
      instance_id = srv.instance_id
      private_ip  = srv.private_ip
      public_ip   = srv.public_ip
    }
  }
}

# Endpoint condicional de conexión a RDS MySQL
output "rds_endpoint" {
  description = "Endpoint de conexión a la instancia RDS MySQL o aviso si la capa de datos está deshabilitada."
  value       = var.crear_subred_datos ? try(aws_db_instance.mysql[0].endpoint, "pendiente") : format("RDS deshabilitado en %s", var.environment)
}

# Dirección de host condicional de RDS MySQL
output "rds_address" {
  description = "Dirección de host de la instancia RDS MySQL."
  value       = var.crear_subred_datos ? try(aws_db_instance.mysql[0].address, "pendiente") : format("RDS deshabilitado en %s", var.environment)
}

# Identificador del snapshot final configurado en RDS
output "rds_snapshot_final" {
  description = "Identificador del snapshot final que se generará al destruir RDS, o estado si se omite."
  value       = var.crear_subred_datos && !local.skip_final_snapshot ? try(aws_db_instance.mysql[0].final_snapshot_identifier, "pendiente") : format("Snapshot final deshabilitado en %s (skip_final_snapshot = true)", var.environment)
}

# Contraseña maestra de la base de datos marcada como sensible
output "db_password" {
  description = "Contraseña generada aleatoriamente para la instancia RDS MySQL."
  value       = random_password.db_password.result
  sensitive   = true
}
