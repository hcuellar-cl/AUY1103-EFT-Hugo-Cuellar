# ==============================================================================
# RED PERIMETRAL Y SALVAGUARDAS DE DESPLIEGUE
# ==============================================================================

# Salvaguardas declarativas con precondiciones de ciclo de vida
resource "terraform_data" "salvaguarda_despliegue" {
  input = local.prefijo

  lifecycle {
    precondition {
      condition     = terraform.workspace == "default" || terraform.workspace == var.environment
      error_message = "El workspace activo (${terraform.workspace}) debe ser 'default' o coincidir con var.environment (${var.environment})."
    }

    precondition {
      condition     = !(local.es_prod && local.tipo_instancia == "t3.micro")
      error_message = "El ambiente de producción (prod) no permite instancias EC2 t3.micro."
    }

    precondition {
      condition     = !(local.es_prod && local.clase_instancia_rds == "db.t3.micro")
      error_message = "El ambiente de producción (prod) no permite instancias RDS db.t3.micro."
    }

    precondition {
      condition     = !(contains(["staging", "prod"], var.environment) && local.ssh_abierto_internet)
      error_message = "Las políticas de seguridad prohíben abrir SSH (puerto 22) a 0.0.0.0/0 en staging o prod."
    }

    precondition {
      condition     = length(data.aws_availability_zones.available.names) >= var.cantidad_zonas
      error_message = "La región seleccionada (${var.aws_region}) no dispone de suficientes zonas activas para cubrir var.cantidad_zonas."
    }
  }
}

# Módulo verificado del Registro Público de Terraform para red VPC multi-AZ
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.21.0"

  name = "${local.prefijo}-vpc"
  cidr = var.vpc_cidr

  azs              = local.zonas
  public_subnets   = local.subredes_publicas
  private_subnets  = local.subredes_privadas
  database_subnets = local.subredes_datos

  create_database_subnet_group           = var.crear_subred_datos
  create_database_subnet_route_table     = var.crear_subred_datos
  create_database_internet_gateway_route = var.crear_subred_datos && local.rds_acceso_operador

  # NAT Gateway único habilitado en staging y prod para paridad de salida privada
  enable_nat_gateway = local.requiere_nat
  single_nat_gateway = local.requiere_nat

  map_public_ip_on_launch = true
  enable_dns_hostnames    = true
  enable_dns_support      = true

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-vpc" })
}

# Registro iterativo de identidad zona-subred indexado por nombre de zona con for_each
resource "terraform_data" "identidad_zona_publica" {
  for_each = local.mapa_zonas_subredes

  input = {
    zona      = each.key
    cidr      = each.value
    subnet_id = module.vpc.public_subnets[index(local.zonas, each.key)]
  }
}
