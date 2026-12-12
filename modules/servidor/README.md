# Módulo Local `./modules/servidor`

Aprovisiona instancias Amazon EC2 estandarizadas con volumen raíz EBS `gp3` cifrado, refuerzo IMDSv2 opcional, reemplazo automático ante cambios de `user_data` y validación previa de Security Groups.

## Entradas Principales

| Variable | Tipo | Obligatoria | Default | Descripción |
|---|---|---|---|---|
| `nombre` | `string` | Sí | — | Etiqueta `Name` de la instancia y prefijo del volumen raíz EBS. |
| `ami_id` | `string` | Sí | — | ID de la AMI Ubuntu 24.04 LTS x86_64 resuelta por `data.aws_ami`. |
| `instance_type` | `string` | No | `"t3.micro"` | Tipo de instancia EC2 validado por expresión regular. |
| `root_volume_size` | `number` | No | `20` | Tamaño en GiB del volumen raíz EBS `gp3` cifrado (`8..100`). |
| `enforce_imdsv2` | `bool` | No | `true` | Exige `http_tokens = "required"` en `metadata_options`. |
| `subnet_id` | `string` | Sí | — | Subred de despliegue dentro de la VPC. |
| `security_group_ids` | `list(string)` | Sí | — | Lista no vacía de Security Groups asociados. |
| `associate_public_ip` | `bool` | No | `true` | Asigna IPv4 pública al iniciar. |
| `key_name` | `string` | No | `"vockey"` | Par de llaves SSH (compatible con `labsuser.pem`). |
| `user_data` | `string` | No | `null` | Script renderizado con `templatefile()`. |
| `tags` | `map(string)` | No | `{}` | Etiquetas transversales heredadas. |
