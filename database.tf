# ==============================================================================
# CAPA DE PERSISTENCIA RELACIONAL — RDS MYSQL 8.0 CONDICIONAL Y SNAPSHOTS
# ==============================================================================

# Contraseña maestra generada aleatoriamente para RDS MySQL
resource "random_password" "db_password" {
  length  = 16
  special = false
}

# Sufijo hexadecimal único por ciclo de vida para el snapshot final
resource "random_id" "snapshot_suffix" {
  count = var.crear_subred_datos ? 1 : 0

  byte_length = 3
}

# Instancia RDS MySQL 8.0 habilitada condicionalmente y protegida según el ambiente
resource "aws_db_instance" "mysql" {
  count = var.crear_subred_datos ? 1 : 0

  identifier        = "${local.prefijo}-mysql"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = local.clase_instancia_rds
  allocated_storage = 20
  storage_type      = "gp2"
  storage_encrypted = true

  # Al restaurar desde un snapshot previo, AWS conserva el nombre de BD y usuario del respaldo
  db_name  = local.snapshot_restauracion_id == null ? "appdb" : null
  username = local.snapshot_restauracion_id == null ? "adminuser" : null
  password = random_password.db_password.result

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [module.sg_rds[0].security_group_id]
  publicly_accessible    = local.rds_acceso_operador
  apply_immediately      = true

  # Alta disponibilidad y protección contra borrado activadas únicamente en prod
  multi_az                = local.rds_multi_az
  deletion_protection     = local.rds_deletion_protection
  backup_retention_period = local.retencion_backups_rds

  # Persistencia declarativa mediante snapshot final y restauración parametrizada
  snapshot_identifier       = local.snapshot_restauracion_id
  skip_final_snapshot       = local.skip_final_snapshot
  final_snapshot_identifier = local.skip_final_snapshot ? null : "${local.prefijo}-final-${random_id.snapshot_suffix[0].hex}"
  copy_tags_to_snapshot     = true

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-mysql" })

  depends_on = [terraform_data.salvaguarda_despliegue]
}
