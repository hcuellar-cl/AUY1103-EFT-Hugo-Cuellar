# Salidas generadas por el bootstrap del backend remoto

output "s3_bucket_name" {
  description = "Nombre del bucket S3 versionado y cifrado para almacenar terraform.tfstate."
  value       = terraform_data.state_bucket.output.bucket_name
}

output "dynamodb_table_name" {
  description = "Nombre de la tabla DynamoDB para state locking (o null si está deshabilitada)."
  value       = var.enable_dynamodb_lock ? aws_dynamodb_table.terraform_locks[0].name : null
}

output "aws_region" {
  description = "Región de AWS donde fue aprovisionado el backend remoto."
  value       = var.aws_region
}

output "backend_hcl_content" {
  description = "Contenido listo para guardar en ../backend.hcl (excluido de Git) e inicializar el proyecto principal."
  value = trimspace(<<-EOT
    bucket       = "${terraform_data.state_bucket.output.bucket_name}"
    key          = "eft-plataforma/terraform.tfstate"
    region       = "${var.aws_region}"
    encrypt      = true
    use_lockfile = true
    ${var.enable_dynamodb_lock ? format("dynamodb_table = \"%s\"", aws_dynamodb_table.terraform_locks[0].name) : "# dynamodb_table deshabilitada (se usa bloqueo nativo S3 use_lockfile = true)"}
  EOT
  )
}
