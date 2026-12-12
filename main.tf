# Definición de fuentes de datos, validaciones de ciclo de vida, módulos y recursos de infraestructura

# ------------------------------------------------------------------------------
# 1. FUENTES DE DATOS (DATA SOURCES)
# ------------------------------------------------------------------------------

# Consulta de zonas de disponibilidad activas excluyendo us-east-1e por compatibilidad con familia t3
data "aws_availability_zones" "available" {
  state         = "available"
  exclude_names = ["us-east-1e"]
}

# Consulta de la región activa del proveedor
data "aws_region" "current" {}

# Consulta de la imagen AMI más reciente de Ubuntu 24.04 LTS con postcondición de arquitectura
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  lifecycle {
    postcondition {
      condition     = self.architecture == "x86_64"
      error_message = "La AMI obtenida debe poseer arquitectura x86_64 compatible con las instancias seleccionadas."
    }
  }
}

# Consulta HTTP para obtener la dirección IP pública actual del operador
data "http" "mi_ip" {
  url = "https://checkip.amazonaws.com"
}

# ------------------------------------------------------------------------------
# 2. SALVAGUARDAS Y PRECONDICIONES DE INFRAESTRUCTURA
# ------------------------------------------------------------------------------

# Recurso de control con precondiciones para validar coherencia de ambiente, zonas y dimensionamiento
resource "terraform_data" "salvaguarda_despliegue" {
  input = local.prefijo

  lifecycle {
    precondition {
      condition     = terraform.workspace == "default" || terraform.workspace == var.environment
      error_message = "El workspace activo (${terraform.workspace}) debe ser 'default' o coincidir con var.environment (${var.environment})."
    }

    precondition {
      condition     = !(local.es_prod && local.tipo_instancia == "t3.micro")
      error_message = "El ambiente de producción (prod) no permite el uso de instancias t3.micro."
    }

    precondition {
      condition     = length(data.aws_availability_zones.available.names) >= var.cantidad_zonas
      error_message = "La región seleccionada no dispone de suficientes zonas activas para cubrir var.cantidad_zonas."
    }
  }
}

# ------------------------------------------------------------------------------
# 3. MÓDULO DEL REGISTRO PÚBLICO: RED VPC
# ------------------------------------------------------------------------------

# Aprovisionamiento de red mediante módulo oficial con subredes y NAT Gateway condicional
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${local.prefijo}-vpc"
  cidr = var.vpc_cidr

  azs              = local.zonas
  public_subnets   = local.subredes_publicas
  private_subnets  = local.subredes_privadas
  database_subnets = local.subredes_datos

  create_database_subnet_group           = var.crear_subred_datos
  create_database_subnet_route_table     = var.crear_subred_datos
  create_database_internet_gateway_route = var.crear_subred_datos

  # El NAT Gateway se habilita únicamente en el ambiente prod (uno solo)
  enable_nat_gateway = local.es_prod
  single_nat_gateway = local.es_prod

  map_public_ip_on_launch = true
  enable_dns_hostnames    = true
  enable_dns_support      = true

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-vpc" })
}

# Registro iterativo de mapeo zona-subred con for_each indexado por nombre de zona
resource "terraform_data" "identidad_zona_publica" {
  for_each = local.mapa_zonas_subredes

  input = {
    zona      = each.key
    cidr      = each.value
    subnet_id = module.vpc.public_subnets[index(local.zonas, each.key)]
  }
}

# ------------------------------------------------------------------------------
# 4. GRUPOS DE SEGURIDAD Y REGLAS FILTRADAS CON BLOQUES DYNAMIC
# ------------------------------------------------------------------------------

# Security Group para el ALB del sitio estático (${prefijo}-web)
resource "aws_security_group" "alb_static_sg" {
  name        = "${local.prefijo}-alb-web-sg"
  description = "Permite trafico HTTP entrante hacia el ALB del sitio estatico"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = local.reglas_alb
    content {
      description = lookup(ingress.value, "description", "HTTP publico")
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = ingress.value.protocol
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Salida irrestricta"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-alb-web-sg" })
}

# Security Group para el ALB de los backends Docker (${prefijo}-api)
resource "aws_security_group" "alb_backend_sg" {
  name        = "${local.prefijo}-alb-api-sg"
  description = "Permite trafico HTTP entrante hacia el ALB de backends"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = local.reglas_alb
    content {
      description = lookup(ingress.value, "description", "HTTP publico")
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = ingress.value.protocol
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Salida irrestricta"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-alb-api-sg" })
}

# Security Group para la instancia del sitio estático con regla SSH condicional solo en dev
resource "aws_security_group" "static_instance_sg" {
  name        = "${local.prefijo}-static-ec2-sg"
  description = "Permite HTTP desde el ALB web y administracion SSH condicional en dev"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP exclusivo desde el ALB del sitio estatico"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_static_sg.id]
  }

  # Bloque dynamic que filtra reglas por ambiente usando for ... if contains()
  dynamic "ingress" {
    for_each = [
      for regla in local.reglas_seguridad : regla
      if contains(regla.ambientes, var.environment)
    ]
    content {
      description = lookup(ingress.value, "description", "Administracion condicional")
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = ingress.value.protocol
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Salida irrestricta para descarga de paquetes"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-static-ec2-sg" })
}

# Security Group para las instancias backend Docker con regla SSH condicional solo en dev
resource "aws_security_group" "backend_instance_sg" {
  name        = "${local.prefijo}-backend-ec2-sg"
  description = "Permite HTTP desde el ALB api y administracion SSH condicional en dev"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP exclusivo desde el ALB de backends"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_backend_sg.id]
  }

  # Bloque dynamic que filtra reglas por ambiente usando for ... if contains()
  dynamic "ingress" {
    for_each = [
      for regla in local.reglas_seguridad : regla
      if contains(regla.ambientes, var.environment)
    ]
    content {
      description = lookup(ingress.value, "description", "Administracion condicional")
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = ingress.value.protocol
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Salida irrestricta para descarga de paquetes e imagenes Docker"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-backend-ec2-sg" })
}

# Security Group condicional para RDS MySQL habilitado cuando var.crear_subred_datos es true
resource "aws_security_group" "rds_sg" {
  count = var.crear_subred_datos ? 1 : 0

  name        = "${local.prefijo}-rds-sg"
  description = "Permite trafico MySQL 3306 desde los backends y desde la IP del operador"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "MySQL desde instancias backend Docker"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.backend_instance_sg.id]
  }

  ingress {
    description = "MySQL desde la IP publica del operador para gestion y pruebas"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [local.ip_operador_cidr]
  }

  egress {
    description = "Salida irrestricta"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-rds-sg" })
}

# ------------------------------------------------------------------------------
# 5. RAMA SITIO WEB ESTÁTICO: ALB (${prefijo}-web) + MÓDULO LOCAL SERVIDOR
# ------------------------------------------------------------------------------

# Application Load Balancer para el sitio estático con nombre acotado con substr()
resource "aws_lb" "static_alb" {
  name               = local.alb_web_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_static_sg.id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(local.tags_comunes, { Name = local.alb_web_name })
}

# Target Group para el sitio estático
resource "aws_lb_target_group" "static_tg" {
  name     = local.tg_web_name
  port     = 80
  protocol = "HTTP"
  vpc_id   = module.vpc.vpc_id

  health_check {
    enabled             = true
    path                = "/"
    port                = "80"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 15
    matcher             = "200"
  }

  deregistration_delay = 30

  tags = merge(local.tags_comunes, { Name = local.tg_web_name })
}

# Listener HTTP:80 para el ALB del sitio estático
resource "aws_lb_listener" "static_listener" {
  load_balancer_arn = aws_lb.static_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.static_tg.arn
  }
}

# Instancia EC2 para el sitio estático utilizando el módulo local y templatefile()
module "servidor_estatico" {
  source = "./modules/servidor"

  nombre              = "${local.prefijo}-web-estatico"
  ami_id              = data.aws_ami.ubuntu.id
  instance_type       = local.tipo_instancia
  subnet_id           = module.vpc.public_subnets[0]
  security_group_ids  = [aws_security_group.static_instance_sg.id]
  associate_public_ip = true
  tags                = local.tags_comunes

  user_data = templatefile("${path.module}/templates/static_web.sh.tftpl", {
    ambiente    = upper(var.environment)
    prefijo     = local.prefijo
    integrantes = local.propietarios
    proyecto    = title(local.proyecto_normalizado)
  })

  depends_on = [terraform_data.salvaguarda_despliegue]
}

# Asociación de la instancia estática con su Target Group
resource "aws_lb_target_group_attachment" "static_attachment" {
  target_group_arn = aws_lb_target_group.static_tg.arn
  target_id        = module.servidor_estatico.instance_id
  port             = 80
}

# ------------------------------------------------------------------------------
# 6. RAMA BACKENDS DOCKER: ALB (${prefijo}-api) + MÓDULO LOCAL ITERADO CON COUNT
# ------------------------------------------------------------------------------

# Application Load Balancer para los backends Docker con nombre acotado con substr()
resource "aws_lb" "backend_alb" {
  name               = local.alb_api_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_backend_sg.id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(local.tags_comunes, { Name = local.alb_api_name })
}

# Target Group para el balanceo Round Robin de los contenedores Docker
resource "aws_lb_target_group" "backend_tg" {
  name     = local.tg_api_name
  port     = 80
  protocol = "HTTP"
  vpc_id   = module.vpc.vpc_id

  health_check {
    enabled             = true
    path                = "/"
    port                = "80"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 15
    matcher             = "200"
  }

  deregistration_delay = 30

  tags = merge(local.tags_comunes, { Name = local.tg_api_name })
}

# Listener HTTP:80 para el ALB de los backends Docker
resource "aws_lb_listener" "backend_listener" {
  load_balancer_arn = aws_lb.backend_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend_tg.arn
  }
}

# Aprovisionamiento iterativo de N servidores backend Docker según el ambiente con count
module "backends" {
  source = "./modules/servidor"
  count  = local.cantidad_backends

  nombre              = format("%s-backend-%02d", local.prefijo, count.index + 1)
  ami_id              = data.aws_ami.ubuntu.id
  instance_type       = local.tipo_instancia
  subnet_id           = module.vpc.public_subnets[count.index % length(module.vpc.public_subnets)]
  security_group_ids  = [aws_security_group.backend_instance_sg.id]
  associate_public_ip = true
  tags                = local.tags_comunes

  user_data = templatefile("${path.module}/templates/backend_docker.sh.tftpl", {
    ambiente    = upper(var.environment)
    prefijo     = local.prefijo
    numero_nodo = count.index + 1
    total_nodos = local.cantidad_backends
    integrantes = local.propietarios
  })

  depends_on = [terraform_data.salvaguarda_despliegue]
}

# Registro iterativo de cada nodo backend en el Target Group del ALB api
resource "aws_lb_target_group_attachment" "backend_attachments" {
  count = local.cantidad_backends

  target_group_arn = aws_lb_target_group.backend_tg.arn
  target_id        = module.backends[count.index].instance_id
  port             = 80
}

# ------------------------------------------------------------------------------
# 7. CAPA DE PERSISTENCIA DE DATOS: RDS MYSQL 8.0 CONDICIONAL
# ------------------------------------------------------------------------------

# Generación de contraseña aleatoria para la instancia RDS MySQL
resource "random_password" "db_password" {
  length  = 16
  special = false
}

# Sufijo hexadecimal único por ciclo de vida para el identificador del snapshot final
resource "random_id" "snapshot_suffix" {
  count = var.crear_subred_datos ? 1 : 0

  byte_length = 3
}

# Instancia RDS MySQL 8.0 habilitada condicionalmente con count y protegida según el ambiente
resource "aws_db_instance" "mysql" {
  count = var.crear_subred_datos ? 1 : 0

  identifier        = "${local.prefijo}-mysql"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = local.clase_instancia_rds
  allocated_storage = 20
  storage_type      = "gp2"

  # Si se restaura desde un snapshot existente, AWS conserva el nombre de BD y usuario del respaldo
  db_name  = local.snapshot_restauracion_id == null ? "appdb" : null
  username = local.snapshot_restauracion_id == null ? "adminuser" : null
  password = random_password.db_password.result

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.rds_sg[0].id]
  publicly_accessible    = true
  apply_immediately      = true

  # Alta disponibilidad y protección contra borrado activadas únicamente en prod mediante operador ternario
  multi_az                = local.rds_multi_az
  deletion_protection     = local.rds_deletion_protection
  backup_retention_period = local.retencion_backups_rds

  # Configuración declarativa de persistencia y restauración desde snapshot
  snapshot_identifier       = local.snapshot_restauracion_id
  skip_final_snapshot       = local.skip_final_snapshot
  final_snapshot_identifier = local.skip_final_snapshot ? null : "${local.prefijo}-final-${random_id.snapshot_suffix[0].hex}"
  copy_tags_to_snapshot     = true

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-mysql" })
}
