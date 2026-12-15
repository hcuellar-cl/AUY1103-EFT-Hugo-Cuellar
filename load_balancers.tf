# ==============================================================================
# BALANCEADORES DE CARGA (APPLICATION LOAD BALANCERS — RAMA WEB Y RAMA API)
# ==============================================================================

# --- Rama Sitio Web Estático (${prefijo}-web) ---

resource "aws_lb" "static_alb" {
  name               = local.alb_web_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [module.sg_alb_web.security_group_id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(local.tags_comunes, { Name = local.alb_web_name })
}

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

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.tags_comunes, { Name = local.tg_web_name })
}

resource "aws_lb_listener" "static_listener" {
  load_balancer_arn = aws_lb.static_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.static_tg.arn
  }
}

resource "aws_lb_target_group_attachment" "static_attachment" {
  target_group_arn = aws_lb_target_group.static_tg.arn
  target_id        = module.servidor_estatico.instance_id
  port             = 80
}

# --- Rama Backends Docker (${prefijo}-api) ---

resource "aws_lb" "backend_alb" {
  name               = local.alb_api_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [module.sg_alb_api.security_group_id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(local.tags_comunes, { Name = local.alb_api_name })
}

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

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.tags_comunes, { Name = local.tg_api_name })
}

resource "aws_lb_listener" "backend_listener" {
  load_balancer_arn = aws_lb.backend_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend_tg.arn
  }
}

resource "aws_lb_target_group_attachment" "backend_attachments" {
  count = local.cantidad_backends

  target_group_arn = aws_lb_target_group.backend_tg.arn
  target_id        = module.backends[count.index].instance_id
  port             = 80
}
