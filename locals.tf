# ==============================================================================
# VALORES CALCULADOS, FUNCIONES BUILT-IN Y MATRIZ DE 4 AMBIENTES
# ==============================================================================

locals {
  # Banderas booleanas de entorno
  es_prod      = var.environment == "prod"
  es_staging   = var.environment == "staging"
  requiere_nat = contains(["staging", "prod"], var.environment)

  # Normalización de cadenas de entrada con trimspace(), lower() y replace()
  empresa_normalizada  = lower(replace(trimspace(var.empresa), " ", "-"))
  proyecto_normalizado = lower(replace(trimspace(var.proyecto), " ", "-"))
  ambiente_normalizado = lower(trimspace(var.environment))

  # Prefijo estandarizado global para toda la plataforma
  prefijo = lower(format("%s-%s-%s", local.empresa_normalizada, local.proyecto_normalizado, local.ambiente_normalizado))

  # Reservar siete caracteres para -web-tg o -api-tg y conservar la identidad del ambiente.
  prefijo_lb   = length(local.prefijo) <= 25 ? local.prefijo : format("%s-%s", substr(local.prefijo, 0, 16), substr(sha1(local.prefijo), 0, 8))
  alb_web_name = "${local.prefijo_lb}-web"
  alb_api_name = "${local.prefijo_lb}-api"
  tg_web_name  = "${local.prefijo_lb}-web-tg"
  tg_api_name  = "${local.prefijo_lb}-api-tg"

  # Normalización de responsables sin duplicados (separador " - " compatible con ELBv2 y RDS)
  integrantes_limpios = [
    for persona in distinct(var.integrantes) : title(lower(trimspace(persona)))
  ]
  propietarios = join(" - ", local.integrantes_limpios)

  # Etiquetas transversales propagadas mediante default_tags y merge()
  tags_comunes = merge(
    {
      Environment = upper(var.environment)
      Owner       = local.propietarios
      Project     = local.proyecto_normalizado
      Region      = var.aws_region
      Asignatura  = "AUY1103-IaC-I"
    },
    {
      ManagedBy = "Terraform"
    }
  )

  # Matriz centralizada de perfiles para los 4 ambientes: dev, qa, staging y prod
  config = {
    dev = {
      backends           = 2
      instance_type      = "t3.micro"
      backup_retention   = 1
      db_class           = "db.t3.micro"
      log_retention_days = 7
      rds_public_access  = true
    }
    qa = {
      backends           = 3
      instance_type      = "t3.micro"
      backup_retention   = 3
      db_class           = "db.t3.micro"
      log_retention_days = 14
      rds_public_access  = false
    }
    staging = {
      backends           = 3
      instance_type      = "t3.small"
      backup_retention   = 5
      db_class           = "db.t3.small"
      log_retention_days = 30
      rds_public_access  = false
    }
    prod = {
      backends           = 4
      instance_type      = "t3.small"
      backup_retention   = 7
      db_class           = "db.t3.small"
      log_retention_days = 90
      rds_public_access  = false
    }
  }

  # Resolución del perfil activo mediante lookup() + sobrescritura opcional con coalesce()
  config_ambiente       = lookup(local.config, var.environment, local.config["dev"])
  cantidad_backends     = lookup(local.config_ambiente, "backends", 2)
  tipo_instancia        = coalesce(var.ec2_instance_type_override, lookup(local.config_ambiente, "instance_type", "t3.micro"))
  clase_instancia_rds   = coalesce(var.rds_instance_class_override, lookup(local.config_ambiente, "db_class", "db.t3.micro"))
  retencion_backups_rds = lookup(local.config_ambiente, "backup_retention", 1)
  retencion_logs_dias   = lookup(local.config_ambiente, "log_retention_days", 7)

  # Selección ordenada de zonas de disponibilidad con sort() y slice()
  zonas = slice(sort(data.aws_availability_zones.available.names), 0, var.cantidad_zonas)

  # Subredes /24 compactas (netnum 1..11) seguras para cualquier VPC entre /16 y /19
  bits_subred = 24 - tonumber(split("/", var.vpc_cidr)[1])
  subredes_publicas = [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, local.bits_subred, idx + 1)
  ]

  subredes_privadas = local.requiere_nat ? [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, local.bits_subred, idx + 5)
  ] : []

  subredes_datos = var.crear_subred_datos ? [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, local.bits_subred, idx + 9)
  ] : []

  # Metadatos derivados de red y colección
  mapa_zonas_subredes  = zipmap(local.zonas, local.subredes_publicas)
  ambientes_soportados = keys(local.config)
  perfiles_config      = values(local.config)
  ip_gateway_vpc       = cidrhost(var.vpc_cidr, 1)
  mascara_vpc          = cidrnetmask(var.vpc_cidr)

  # Alta disponibilidad, protección contra borrado y política de snapshot en RDS
  rds_multi_az            = local.es_prod ? true : false
  rds_deletion_protection = local.es_prod ? true : false
  rds_acceso_operador     = var.security_policy.allow_operator_rds_access != null ? var.security_policy.allow_operator_rds_access : lookup(local.config_ambiente, "rds_public_access", false)

  # En qa, staging y prod siempre se genera snapshot final; en dev depende de var.conservar_datos
  skip_final_snapshot = !(contains(["qa", "staging", "prod"], var.environment) || var.conservar_datos)

  # Normalización del identificador de snapshot para restauración declarativa
  snapshot_restauracion_id = (
    var.snapshot_restauracion != null && trimspace(coalesce(var.snapshot_restauracion, "_")) != "_" && trimspace(coalesce(var.snapshot_restauracion, "_")) != ""
  ) ? trimspace(var.snapshot_restauracion) : null

  # Dirección IP pública del operador en formato CIDR /32
  ip_operador_cidr = "${trimspace(data.http.mi_ip.response_body)}/32"

  # ----------------------------------------------------------------------------
  # POLÍTICAS DE SEGURIDAD PARAMETRIZADAS PARA ./modules/seguridad
  # ----------------------------------------------------------------------------
  ssh_habilitado       = contains(var.security_policy.ssh_enabled_environments, var.environment)
  ssh_cidrs_efectivos  = distinct(concat([local.ip_operador_cidr], var.security_policy.ssh_extra_cidrs))
  ssh_abierto_internet = local.ssh_habilitado && contains(local.ssh_cidrs_efectivos, "0.0.0.0/0")

  # Reglas de entrada parametrizadas para los balanceadores públicos (ALB Web y ALB API)
  reglas_ingress_alb = [
    for puerto in distinct(var.security_policy.alb_ingress_ports) : {
      description = format("Trafico entrante puerto %d hacia ALB (%s)", puerto, upper(var.environment))
      from_port   = puerto
      to_port     = puerto
      protocol    = "tcp"
      cidr_blocks = var.security_policy.alb_allowed_cidrs
    }
  ]

  # Reglas administrativas SSH condicionales filtradas dinámicamente con for ... if
  reglas_ssh_condicionales = [
    for regla in [
      {
        description = format("Administracion SSH condicionada en %s", upper(var.environment))
        from_port   = 22
        to_port     = 22
        protocol    = "tcp"
        cidr_blocks = local.ssh_cidrs_efectivos
        ambientes   = var.security_policy.ssh_enabled_environments
      }
      ] : {
      description = regla.description
      from_port   = regla.from_port
      to_port     = regla.to_port
      protocol    = regla.protocol
      cidr_blocks = regla.cidr_blocks
    }
    if contains(regla.ambientes, var.environment)
  ]

  # Resumen estructurado serializado con jsonencode() para SSM Parameter Store
  resumen_operativo_json = jsonencode({
    environment        = var.environment
    region             = var.aws_region
    prefix             = local.prefijo
    ec2_instance_type  = local.tipo_instancia
    rds_instance_class = local.clase_instancia_rds
    backends           = local.cantidad_backends
    azs                = local.zonas
    nat_gateway        = local.requiere_nat
    rds_multi_az       = local.rds_multi_az
    ssh_enabled        = local.ssh_habilitado
    alb_ports          = var.security_policy.alb_ingress_ports
    log_retention_days = local.retencion_logs_dias
  })
}
