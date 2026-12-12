# Definición de valores calculados, transformaciones con funciones built-in y matriz por ambiente
locals {
  # Condición booleana que identifica si el despliegue corresponde a producción
  es_prod = var.environment == "prod"

  # Normalización de cadenas de entrada eliminando espacios laterales y reemplazando espacios internos
  empresa_normalizada  = lower(replace(trimspace(var.empresa), " ", "-"))
  proyecto_normalizado = lower(replace(trimspace(var.proyecto), " ", "-"))
  ambiente_normalizado = lower(trimspace(var.environment))

  # Construcción del prefijo estandarizado para todos los recursos
  prefijo = lower(format("%s-%s-%s", local.empresa_normalizada, local.proyecto_normalizado, local.ambiente_normalizado))

  # Nombres truncados a un máximo de 32 caracteres para balanceadores ALB y Target Groups
  alb_web_name = substr(format("%s-web", local.prefijo), 0, 32)
  alb_api_name = substr(format("%s-api", local.prefijo), 0, 32)
  tg_web_name  = substr(format("%s-web-tg", local.prefijo), 0, 32)
  tg_api_name  = substr(format("%s-api-tg", local.prefijo), 0, 32)

  # Formateo de lista de responsables sin duplicados y en formato Title Case
  # Se utiliza el separador " - " en join() dado que AWS ELBv2 y RDS no admiten comas en valores de etiquetas
  integrantes_limpios = [
    for persona in distinct(var.integrantes) : title(lower(trimspace(persona)))
  ]
  propietarios = join(" - ", local.integrantes_limpios)

  # Mapa de etiquetas comunes combinadas con merge()
  tags_comunes = merge(
    {
      Environment = upper(var.environment)
      Owner       = local.propietarios
      Project     = local.proyecto_normalizado
      Asignatura  = "Infraestructura-Como-Codigo-I"
    },
    {
      ManagedBy = "Terraform"
    }
  )

  # Mapa de configuración centralizado por ambiente según matriz estándar
  config = {
    dev = {
      backends         = 2
      instance_type    = "t3.micro"
      backup_retention = 1
      db_class         = "db.t3.micro"
    }
    qa = {
      backends         = 3
      instance_type    = "t3.micro"
      backup_retention = 3
      db_class         = "db.t3.micro"
    }
    prod = {
      backends         = 4
      instance_type    = "t3.small"
      backup_retention = 7
      db_class         = "db.t3.small"
    }
  }

  # Obtención de la configuración del ambiente actual mediante lookup() con respaldo por defecto
  config_ambiente       = lookup(local.config, var.environment, local.config["dev"])
  cantidad_backends     = lookup(local.config_ambiente, "backends", 2)
  tipo_instancia        = lookup(local.config_ambiente, "instance_type", "t3.micro")
  retencion_backups_rds = lookup(local.config_ambiente, "backup_retention", 1)
  clase_instancia_rds   = lookup(local.config_ambiente, "db_class", "db.t3.micro")

  # Selección de zonas de disponibilidad con slice() según var.cantidad_zonas
  zonas = slice(sort(data.aws_availability_zones.available.names), 0, var.cantidad_zonas)

  # Generación dinámica de subredes públicas con cidrsubnet() y expresión for
  subredes_publicas = [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 8, idx + 1)
  ]

  # Generación condicional de subredes privadas para asociar el NAT Gateway en producción
  subredes_privadas = local.es_prod ? [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 8, idx + 21)
  ] : []

  # Generación condicional de subredes de datos cuando var.crear_subred_datos es true
  subredes_datos = var.crear_subred_datos ? [
    for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 8, idx + 11)
  ] : []

  # Mapeo de zonas a subredes públicas y metadatos de red derivados con cidrhost() y cidrnetmask()
  mapa_zonas_subredes  = zipmap(local.zonas, local.subredes_publicas)
  ambientes_soportados = keys(local.config)
  perfiles_config      = values(local.config)
  ip_gateway_vpc       = cidrhost(var.vpc_cidr, 1)
  mascara_vpc          = cidrnetmask(var.vpc_cidr)

  # Parámetros condicionales de alta disponibilidad y protección en RDS
  rds_multi_az            = local.es_prod ? true : false
  rds_deletion_protection = local.es_prod ? true : false

  # Cálculo de skip_final_snapshot con condición lógica compuesta (|| y !)
  # En qa y prod siempre se genera snapshot final (skip = false); en dev depende de var.conservar_datos
  skip_final_snapshot = !(local.es_prod || var.environment == "qa" || var.conservar_datos)

  # Resolución del identificador de snapshot para restauración (null si está vacío o no definido)
  snapshot_restauracion_id = (
    var.snapshot_restauracion != null && trimspace(coalesce(var.snapshot_restauracion, "_")) != "_" && trimspace(coalesce(var.snapshot_restauracion, "_")) != ""
  ) ? trimspace(var.snapshot_restauracion) : null

  # Dirección IP pública del operador en formato CIDR /32
  ip_operador_cidr = "${trimspace(data.http.mi_ip.response_body)}/32"

  # Reglas de ingreso para los balanceadores públicos
  reglas_alb = {
    http_publico = {
      port        = 80
      protocol    = "tcp"
      description = "Trafico HTTP entrante desde Internet"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  # Catálogo de reglas de administración condicionales por ambiente
  reglas_seguridad = [
    {
      port        = 22
      protocol    = "tcp"
      description = "Regla de administracion SSH desde IP del operador"
      cidr_blocks = [local.ip_operador_cidr]
      ambientes   = ["dev"]
    }
  ]

  # Reglas filtradas dinámicamente según el ambiente activo
  reglas_administracion_activas = [
    for regla in local.reglas_seguridad : regla
    if contains(regla.ambientes, var.environment)
  ]
}
