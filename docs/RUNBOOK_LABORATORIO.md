# Runbook de Despliegue y Validación en Laboratorio

**Asignatura:** AUY1103 — Infraestructura como Código I  
**Entorno objetivo:** AWS Academy Learner Lab + Terraform CLI (`>= 1.6.0`)

---

## 0. Prerrequisitos

1. Confirmar acceso al repositorio público:
   `https://github.com/hcuellar-cl/AUY1103-EFT-Hugo-Cuellar`
2. Iniciar **AWS Academy Learner Lab** y verificar sesión activa (*AWS Details → AWS CLI*).
3. Guardar las credenciales temporales de la sesión en un archivo local fuera del repositorio (por ejemplo `../credentials.env`) y cargarlas sin exponerlas:
   ```bash
   export AWS_SHARED_CREDENTIALS_FILE="$PWD/../credentials.env"
   aws sts get-caller-identity --query 'Arn' --output text
   ```
   *(También pueden exportarse `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` y `AWS_SESSION_TOKEN` directamente en la terminal).*
4. Verificar versiones de herramientas instaladas:
   ```bash
   terraform version   # >= 1.6.0 (en Ubuntu: sudo snap install terraform --classic)
   aws --version
   git --version
   ```

---

## 1. Fases del Flujo Operativo

| Fase | Objetivo Operativo |
|---|---|
| **Fase 1 · Clonado y Pruebas Offline** | Clonar el repositorio, revisar historial `v1.0-base-ep3` → `v2.0-eft-final` y validar la suite `terraform test` (12/12 sin costo). |
| **Fase 2 · Bootstrap Backend Remoto** | Desplegar `backend-setup/` (S3 versionado + AES256 + bloqueo) y generar `backend.hcl` local. |
| **Fase 3 · Despliegue Ambiente `dev`** | Inicializar con backend S3, ejecutar `plan`/`apply` con `env/dev.tfvars` y verificar ALB Web, ALB API Docker, RDS, SSM y CloudWatch. |
| **Fase 4 · Multi-Ambiente y Overrides** | Comparar planes `qa`, `staging` y `prod`; demostrar parametrización de tamaño EC2/RDS, región alternativa y políticas de seguridad. |
| **Fase 5 · Persistencia RDS y *Drift*** | Ejecutar ciclo de persistencia RDS (`test_rds.py` → snapshot → restauración) y ejercicio de detección/corrección de *drift*. |
| **Fase 6 · Desmantelamiento Seguro** | Ejecutar `terraform destroy` del stack principal y luego `terraform destroy` en `backend-setup/`; confirmar 0 recursos residuales. |

---

## 2. Secuencia de Comandos Paso a Paso

### Paso 1 — Clonar y verificar pruebas unitarias offline (sin costo)

```bash
git clone https://github.com/hcuellar-cl/AUY1103-EFT-Hugo-Cuellar.git
cd AUY1103-EFT-Hugo-Cuellar

# Inspeccionar evolución v1.0-base-ep3 -> v2.0-eft-final
git log --oneline --decorate

# Validación offline inicial
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
terraform test -verbose
```

### Paso 2 — Aprovisionar el Backend Remoto S3 + Locking

```bash
cd backend-setup
terraform init
terraform validate
terraform apply -auto-approve

# Generar archivo local backend.hcl (ignorado por .gitignore)
terraform output -raw backend_hcl_content > ../backend.hcl
cd ..

# Inicializar módulo raíz apuntando al backend remoto S3
terraform init -backend-config=backend.hcl -reconfigure
```

### Paso 3 — Desplegar Ambiente `dev`

```bash
terraform plan -var-file="env/dev.tfvars" -out="dev.tfplan"
terraform apply "dev.tfplan"

# Revisar salidas y estado remoto
terraform output
terraform state list
```

### Paso 4 — Verificación Funcional de los Recursos Desplegados

```bash
# 1. Sitio web estático (Apache2)
WEB_DNS=$(terraform output -raw alb_static_dns_name)
curl -s "http://${WEB_DNS}" | grep -E "AMBIENTE|Región|Instancia|Prefijo"

# 2. Balanceo Round Robin de los contenedores Docker
API_DNS=$(terraform output -raw alb_backend_dns_name)
for i in 1 2 3 4; do
  curl -s "http://${API_DNS}" | grep -oE "Backend-[0-9]+ de [0-9]+|Nodo: [a-f0-9]+"
done

# 3. Nuevos objetos: AWS SSM Parameter Store y CloudWatch Logs
aws ssm get-parameters-by-path --path "/auy1103/empresa-proyecto-dev" --query 'Parameters[*].[Name,Value]' --output table
aws logs describe-log-groups --log-group-name-prefix "/auy1103/empresa-proyecto-dev" --query 'logGroups[*].[logGroupName,retentionInDays]' --output table

# 4. Conectividad e inserción inicial en RDS MySQL 8.0
python3 scripts/test_rds.py

# 5. Idempotencia ("No changes")
terraform plan -var-file="env/dev.tfvars"
```

### Paso 5 — Validación Multi-Ambiente (4 Ambientes) y Parametrizaciones

```bash
# Comparar planes en los cuatro ambientes (sin aplicar costos innecesarios en qa/staging/prod)
terraform plan -var-file="env/qa.tfvars"
terraform plan -var-file="env/staging.tfvars"
terraform plan -var-file="env/prod.tfvars"

# Demostrar parametrización de tamaño de instancia y región alternativa
terraform plan -var-file="env/staging.tfvars" \
  -var="aws_region=us-west-2" \
  -var="ec2_instance_type_override=t3.medium" \
  -var="rds_instance_class_override=db.t3.medium"

# Demostrar parametrización de políticas de seguridad (puertos ALB + SSH en qa)
terraform plan -var-file="env/qa.tfvars" \
  -var='security_policy={alb_ingress_ports=[80,443],ssh_enabled_environments=["dev","qa"],allow_operator_rds_access=true,enforce_imdsv2=true}'

# Comprobar salvaguardas (debe fallar controladamente con mensaje claro)
terraform plan -var-file="env/prod.tfvars" -var="ec2_instance_type_override=t3.micro"
```

### Paso 6 — Ejercicio de Persistencia RDS (Snapshot → Destroy → Restore)

```bash
# Habilitar snapshot final en dev y verificar identificador
terraform apply -var-file="env/dev.tfvars" -var="conservar_datos=true" -auto-approve
SNAP_ID=$(terraform output -raw rds_snapshot_final)
echo "Snapshot planificado: $SNAP_ID"

# Destruir únicamente la instancia RDS generando el snapshot final
terraform destroy -target='aws_db_instance.mysql[0]' -var-file="env/dev.tfvars" -var="conservar_datos=true" -auto-approve

# Restaurar declarativamente desde el snapshot y comprobar que el registro persiste
terraform apply -var-file="env/dev.tfvars" -var="conservar_datos=true" -var="snapshot_restauracion=${SNAP_ID}" -auto-approve
python3 scripts/test_rds.py
```

### Paso 7 — Desmantelamiento Manual al Finalizar la Sesión

> Ejecutar **siempre de forma manual** al concluir las pruebas para evitar consumo de presupuesto en AWS Academy Learner Lab:

```bash
# 1. Destruir la plataforma principal sin snapshot residual en dev
terraform apply -var-file="env/dev.tfvars" -var="conservar_datos=false" -auto-approve
terraform destroy -var-file="env/dev.tfvars" -var="conservar_datos=false"

# 2. Destruir el backend remoto (vacía versiones S3 y elimina tabla DynamoDB)
cd backend-setup
terraform destroy
cd ..
rm -f backend.hcl dev.tfplan .rds_last_password
```

---

## 3. Checklist de Verificación y Evidencias

- [ ] Salida de `terraform test -verbose` (`12 passed, 0 failed`).
- [ ] Evidencia del bucket S3 de estado remoto (`aws s3 ls s3://<bucket>/eft-plataforma/`) y versionado habilitado.
- [ ] Salida de `terraform apply` en `dev` + `terraform state list` + `terraform output`.
- [ ] Respuesta HTTP del ALB Web (Apache2) y rotación Round Robin en el ALB API (contenedores Docker).
- [ ] Lectura de parámetros en AWS SSM Parameter Store y retención en CloudWatch Logs.
- [ ] Comparativa de planes para `dev`, `qa`, `staging` y `prod`, más demostración de *override* de instancia, región y política de seguridad.
- [ ] Evidencia de detección y resolución de *drift* (`terraform plan -refresh-only` → `terraform apply` → `No changes`; ver [DRIFT_Y_DEBUGGING.md](DRIFT_Y_DEBUGGING.md)).
- [ ] Confirmación final de `Destroy complete!` al cierre de las pruebas.
