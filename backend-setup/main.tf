# ==============================================================================
# BOOTSTRAP: Backend Remoto de Terraform (S3 + Locking Compatible Learner Lab)
# ==============================================================================
# En AWS Academy Learner Lab, las políticas SCP bloquean la acción
# s3:GetBucketObjectLockConfiguration (HTTP 403) invocada por el recurso
# aws_s3_bucket en el proveedor hashicorp/aws >= 5.83 (incluida la rama 6.x).
# Para garantizar compatibilidad real en laboratorio, el bucket se aprovisiona
# y endurece de forma declarativa e idempotente con terraform_data + aws s3api.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.tags_backend
  }
}

locals {
  proyecto_limpio = lower(replace(trimspace(var.project_slug), " ", "-"))
  owner_limpio    = title(lower(trimspace(var.owner)))
  bucket_name     = substr(format("%s-tfstate-%s", local.proyecto_limpio, random_id.suffix.hex), 0, 63)
  lock_table_name = format("%s-tfstate-locks-%s", local.proyecto_limpio, random_id.suffix.hex)

  tags_backend = {
    Environment = "MANAGEMENT"
    Owner       = local.owner_limpio
    Project     = local.proyecto_limpio
    Asignatura  = "AUY1103"
    ManagedBy   = "Terraform-Bootstrap"
  }
}

resource "random_id" "suffix" {
  byte_length = 4
}

# Bucket S3 endurecido (Versioning + SSE-AES256 + Public Access Block) vía aws s3api
resource "terraform_data" "state_bucket" {
  input = {
    bucket_name          = local.bucket_name
    region               = var.aws_region
    force_destroy_bucket = var.force_destroy_bucket
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      BUCKET="${self.input.bucket_name}"
      REGION="${self.input.region}"

      if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
        if [ "$REGION" = "us-east-1" ]; then
          aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
        else
          aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
            --create-bucket-configuration LocationConstraint="$REGION"
        fi
      fi

      aws s3api put-bucket-versioning \
        --bucket "$BUCKET" \
        --region "$REGION" \
        --versioning-configuration Status=Enabled

      aws s3api put-bucket-encryption \
        --bucket "$BUCKET" \
        --region "$REGION" \
        --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

      aws s3api put-public-access-block \
        --bucket "$BUCKET" \
        --region "$REGION" \
        --public-access-block-configuration \
        BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      if [ "${self.input.force_destroy_bucket}" != "true" ]; then
        echo "force_destroy_bucket=false: se conserva el bucket ${self.input.bucket_name}."
        exit 0
      fi

      BUCKET="${self.input.bucket_name}"
      REGION="${self.input.region}"

      if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
        aws s3api list-object-versions --bucket "$BUCKET" --region "$REGION" \
          --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json > /tmp/tf_s3_versions.json || true
        if grep -q '"Key"' /tmp/tf_s3_versions.json 2>/dev/null; then
          aws s3api delete-objects --bucket "$BUCKET" --region "$REGION" --delete file:///tmp/tf_s3_versions.json >/dev/null || true
        fi

        aws s3api list-object-versions --bucket "$BUCKET" --region "$REGION" \
          --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}' --output json > /tmp/tf_s3_markers.json || true
        if grep -q '"Key"' /tmp/tf_s3_markers.json 2>/dev/null; then
          aws s3api delete-objects --bucket "$BUCKET" --region "$REGION" --delete file:///tmp/tf_s3_markers.json >/dev/null || true
        fi

        rm -f /tmp/tf_s3_versions.json /tmp/tf_s3_markers.json
        aws s3api delete-bucket --bucket "$BUCKET" --region "$REGION"
      fi
    EOT
  }
}

# Tabla DynamoDB opcional para bloqueo de estado en versiones de Terraform < 1.10
# En Terraform >= 1.10 también puede utilizarse el bloqueo nativo de S3 (use_lockfile = true).
resource "aws_dynamodb_table" "terraform_locks" {
  count = var.enable_dynamodb_lock ? 1 : 0

  name         = local.lock_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Name = local.lock_table_name
  }
}
