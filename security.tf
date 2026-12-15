# ==============================================================================
# SEGURIDAD DE RED — Refactorización Mediante Módulo Local ./modules/seguridad
# ==============================================================================

# 1. Security Group para el ALB del sitio web estático
module "sg_alb_web" {
  source = "./modules/seguridad"

  name          = "${local.prefijo}-alb-web-sg"
  description   = "Permite trafico entrante parametrizado hacia el ALB del sitio estatico"
  vpc_id        = module.vpc.vpc_id
  tier          = "edge"
  ingress_rules = local.reglas_ingress_alb
  tags          = local.tags_comunes
}

# 2. Security Group para el ALB de los backends Docker
module "sg_alb_api" {
  source = "./modules/seguridad"

  name          = "${local.prefijo}-alb-api-sg"
  description   = "Permite trafico entrante parametrizado hacia el ALB de backends Docker"
  vpc_id        = module.vpc.vpc_id
  tier          = "edge"
  ingress_rules = local.reglas_ingress_alb
  tags          = local.tags_comunes
}

# 3. Security Group para la instancia EC2 del sitio estático (HTTP desde ALB + SSH condicional)
module "sg_ec2_web" {
  source = "./modules/seguridad"

  name        = "${local.prefijo}-static-ec2-sg"
  description = "Permite HTTP exclusivo desde el ALB web y administracion SSH segun politica"
  vpc_id      = module.vpc.vpc_id
  tier        = "compute"
  ingress_rules = flatten([
    [
      {
        description     = "HTTP exclusivo desde el ALB del sitio estatico"
        from_port       = 80
        to_port         = 80
        protocol        = "tcp"
        security_groups = [module.sg_alb_web.security_group_id]
      }
    ],
    local.reglas_ssh_condicionales
  ])
  tags = local.tags_comunes
}

# 4. Security Group para los nodos backend Docker (HTTP desde ALB API + SSH condicional)
module "sg_ec2_backend" {
  source = "./modules/seguridad"

  name        = "${local.prefijo}-backend-ec2-sg"
  description = "Permite HTTP exclusivo desde el ALB api y administracion SSH segun politica"
  vpc_id      = module.vpc.vpc_id
  tier        = "compute"
  ingress_rules = flatten([
    [
      {
        description     = "HTTP exclusivo desde el ALB de backends Docker"
        from_port       = 80
        to_port         = 80
        protocol        = "tcp"
        security_groups = [module.sg_alb_api.security_group_id]
      }
    ],
    local.reglas_ssh_condicionales
  ])
  tags = local.tags_comunes
}

# 5. Security Group condicional para RDS MySQL 8.0 (puerto 3306 desde backends y operador opcional)
module "sg_rds" {
  source = "./modules/seguridad"
  count  = var.crear_subred_datos ? 1 : 0

  name        = "${local.prefijo}-rds-sg"
  description = "Permite trafico MySQL 3306 desde los backends y opcionalmente desde la IP del operador"
  vpc_id      = module.vpc.vpc_id
  tier        = "data"
  ingress_rules = flatten([
    [
      {
        description     = "MySQL desde instancias backend Docker"
        from_port       = 3306
        to_port         = 3306
        protocol        = "tcp"
        security_groups = [module.sg_ec2_backend.security_group_id]
      }
    ],
    local.rds_acceso_operador ? [
      {
        description = "MySQL desde la IP publica del operador para gestion y pruebas"
        from_port   = 3306
        to_port     = 3306
        protocol    = "tcp"
        cidr_blocks = [local.ip_operador_cidr]
      }
    ] : []
  ])
  tags = local.tags_comunes
}
