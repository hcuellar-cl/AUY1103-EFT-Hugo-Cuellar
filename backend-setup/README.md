# Bootstrap de Backend Remoto (S3 + Locking)

Este subproyecto aprovisiona de forma desacoplada los recursos necesarios para almacenar y bloquear el archivo de estado (`terraform.tfstate`) del proyecto principal.

## Características de Integridad y Seguridad

- **Versionado habilitado (`Versioning: Enabled`):** permite recuperar versiones previas del archivo de estado ante corrupción o modificaciones accidentales.
- **Cifrado en reposo (`AES256`):** protege atributos sensibles persistidos en el estado (como endpoints o contraseñas gestionadas).
- **Bloqueo de acceso público completo:** bloquea ACLs y políticas públicas sobre el bucket.
- **Bloqueo concurrente (*State Locking*):** habilita soporte tanto para bloqueo nativo en S3 (`use_lockfile = true`, disponible desde Terraform 1.10+) como para una tabla `aws_dynamodb_table` (`LockID`, `PAY_PER_REQUEST`).
- **Compatibilidad con AWS Academy Learner Lab:** evita el error `403 AccessDenied` en `s3:GetBucketObjectLockConfiguration` de la SCP utilizando `terraform_data` + `aws s3api`.

## Uso Rápido

```bash
cd backend-setup
terraform init
terraform apply -auto-approve
terraform output -raw backend_hcl_content > ../backend.hcl

cd ..
terraform init -backend-config=backend.hcl -migrate-state
```
