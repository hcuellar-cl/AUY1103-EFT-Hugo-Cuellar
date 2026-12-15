# ==============================================================================
# Configuración Parcial del Backend Remoto S3
# ==============================================================================
# Los valores concretos (bucket, key, region, locking) se inyectan mediante un
# archivo local 'backend.hcl' (ignorado por Git) o flags '-backend-config':
#
#   terraform init -backend-config=backend.hcl
#
# Para validación offline o ejecución de 'terraform test' sin credenciales AWS:
#
#   terraform init -backend=false
#
# Consulte 'backend.hcl.example' y el subproyecto 'backend-setup/'.

terraform {
  backend "s3" {}
}
