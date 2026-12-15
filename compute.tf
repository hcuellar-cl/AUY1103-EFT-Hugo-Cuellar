# ==============================================================================
# CAPA DE CÓMPUTO — Invocación del Módulo Local ./modules/servidor
# ==============================================================================

# Instancia EC2 para el sitio web estático (Apache2 + templatefile)
module "servidor_estatico" {
  source = "./modules/servidor"

  nombre              = "${local.prefijo}-web-estatico"
  ami_id              = data.aws_ami.ubuntu.id
  instance_type       = local.tipo_instancia
  root_volume_size    = var.root_volume_size
  enforce_imdsv2      = var.security_policy.enforce_imdsv2
  subnet_id           = module.vpc.public_subnets[0]
  security_group_ids  = [module.sg_ec2_web.security_group_id]
  associate_public_ip = true
  tags                = local.tags_comunes

  user_data = templatefile("${path.module}/templates/static_web.sh.tftpl", {
    ambiente      = upper(var.environment)
    region        = var.aws_region
    instance_type = local.tipo_instancia
    prefijo       = local.prefijo
    integrantes   = local.propietarios
    proyecto      = title(local.proyecto_normalizado)
  })

  depends_on = [terraform_data.salvaguarda_despliegue]
}

# Aprovisionamiento iterativo de N nodos backend Docker según el ambiente con count
module "backends" {
  source = "./modules/servidor"
  count  = local.cantidad_backends

  nombre              = format("%s-backend-%02d", local.prefijo, count.index + 1)
  ami_id              = data.aws_ami.ubuntu.id
  instance_type       = local.tipo_instancia
  root_volume_size    = var.root_volume_size
  enforce_imdsv2      = var.security_policy.enforce_imdsv2
  subnet_id           = module.vpc.public_subnets[count.index % length(module.vpc.public_subnets)]
  security_group_ids  = [module.sg_ec2_backend.security_group_id]
  associate_public_ip = true
  tags                = local.tags_comunes

  user_data = templatefile("${path.module}/templates/backend_docker.sh.tftpl", {
    ambiente      = upper(var.environment)
    region        = var.aws_region
    instance_type = local.tipo_instancia
    prefijo       = local.prefijo
    numero_nodo   = count.index + 1
    total_nodos   = local.cantidad_backends
    integrantes   = local.propietarios
  })

  depends_on = [terraform_data.salvaguarda_despliegue]
}
