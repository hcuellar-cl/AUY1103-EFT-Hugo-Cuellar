# ==============================================================================
# MÓDULO LOCAL: SERVIDOR (Instancias EC2 + Volumen Raíz EBS gp3 Cifrado + IMDSv2)
# ==============================================================================

resource "aws_instance" "this" {
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = var.subnet_id
  key_name      = var.key_name

  vpc_security_group_ids      = var.security_group_ids
  associate_public_ip_address = var.associate_public_ip
  user_data                   = var.user_data
  user_data_replace_on_change = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    encrypted             = true
    delete_on_termination = true

    tags = merge(
      var.tags,
      {
        Name = "${var.nombre}-root-ebs"
      }
    )
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = var.enforce_imdsv2 ? "required" : "optional"
    http_put_response_hop_limit = 2
  }

  tags = merge(
    var.tags,
    {
      Name = var.nombre
    }
  )

  lifecycle {
    precondition {
      condition     = length(var.security_group_ids) >= 1
      error_message = "El módulo servidor requiere al menos un Security Group asociado."
    }
  }
}
