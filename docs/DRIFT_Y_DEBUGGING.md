# Protocolo de Gestión de Drift y Catálogo de Debugging

Este documento consolida los procedimientos operativos para **detectar y corregir discrepancias de estado (*configuration drift*)** frente al backend remoto S3 y las **técnicas sistemáticas de depuración (*debugging*)** aplicadas al proyecto.

---

## 1. Detección y Corrección de Discrepancias (*Drift*)

El *drift* ocurre cuando el estado real de un recurso en AWS diverge del estado registrado en `terraform.tfstate` (almacenado en S3) debido a cambios manuales fuera de banda desde la consola AWS, CLI o procesos externos.

### 1.1 Escenario Reproducible en Laboratorio (Security Group / Etiqueta EC2)

Con el ambiente `dev` desplegado y el estado remoto sincronizado en S3:

1. **Introducir una discrepancia controlada fuera de banda** (por ejemplo, agregar manualmente una regla TCP/8080 no declarada en el Security Group del ALB Web):
   ```bash
   SG_ALB_WEB=$(terraform output -json security_group_ids | python3 -c "import sys,json; print(json.load(sys.stdin)['alb_web'])")
   aws ec2 authorize-security-group-ingress \
     --group-id "$SG_ALB_WEB" \
     --protocol tcp --port 8080 --cidr 203.0.113.0/24
   ```
2. **Detectar el *drift* sin alterar recursos ni el archivo de estado:**
   ```bash
   terraform plan -refresh-only -var-file="env/dev.tfvars"
   ```
   Terraform consulta la API de AWS y reporta `Objects have changed outside of Terraform`, exhibiendo la regla entrante en el puerto `8080` ausente en el código HCL.
3. **Evaluar el plan de remediación completo:**
   ```bash
   terraform plan -var-file="env/dev.tfvars"
   ```
   Terraform propone actualizar en sitio (`~ update in-place`) `module.sg_alb_web.aws_security_group.this`, revocando la regla no autorizada para restablecer la especificación declarativa.

### 1.2 Tres Técnicas de Resolución según el Caso Operativo

| Escenario de Discrepancia | Estrategia Recomendada | Comandos Exactos |
|---|---|---|
| **Cambio manual no autorizado** (regla SG extra, tag alterado) | **Reconciliar AWS hacia el código HCL** (IaC como fuente de verdad). | `terraform apply -var-file="env/dev.tfvars"` seguido de `terraform plan -var-file="env/dev.tfvars"` verificando `No changes`. |
| **Cambio legítimo realizado por emergencia** (ej. ampliación de CIDR corporativo) | **Adoptar el cambio en el estado y sincronizar el código HCL.** | 1) Actualizar `var.security_policy` en HCL.<br/>2) `terraform apply -refresh-only -var-file="env/dev.tfvars"`<br/>3) Verificar `terraform plan` con `No changes`. |
| **Recurso dañado o eliminado manualmente en AWS** | **Reconstrucción controlada o importación al estado remoto.** | Si fue borrado en consola: `terraform apply` lo recrea automáticamente.<br/>Si está degradado: `terraform apply -replace="module.servidor_estatico.aws_instance.this"`.<br/>Si existe en AWS fuera del estado: bloque `import { to = ... id = ... }` o `terraform import`. |

---

## 2. Toolkit de Debugging en Terraform

| Herramienta / Comando | Propósito de Diagnóstico | Ejemplo de Aplicación |
|---|---|---|
| `terraform fmt -check -recursive` | Detecta errores de formato y bloques mal cerrados. | Verificación rápida previa a `validate` y *commit*. |
| `terraform validate` | Valida sintaxis HCL, tipos de variables, referencias internas y reglas estáticas de `lifecycle`. | Detecta expresiones inválidas como `prevent_destroy = local.es_prod`. |
| `terraform console -var-file="env/staging.tfvars"` | Evalúa expresiones, funciones *built-in* y salidas de `locals` de forma interactiva. | Probar `cidrsubnet("10.2.0.0/16", 8, 5)`, `local.alb_web_name`, `local.reglas_ingress_alb`. |
| `TF_LOG=DEBUG TF_LOG_PATH=terraform.log terraform plan ...` | Traza llamadas HTTP al proveedor AWS, errores de API (`400`/`403`) y resolución de módulos. | Diagnosticar bloqueos SCP de AWS Academy o rechazos de validación de etiquetas. |
| `terraform graph` | Expone el grafo acíclico dirigido (DAG) de dependencias para identificar ciclos o faltas de `depends_on`. | Confirmar orden `salvaguarda_despliegue → compute/database` y encadenamiento entre SGs. |
| `terraform test -verbose` | Ejecuta validaciones declarativas y casos de fallo esperado (`expect_failures`) con `mock_provider`. | Comprobar los 4 ambientes y guardas de seguridad sin incurrir en costos ni esperar `apply`. |

---

## 3. Catálogo de Incidencias Diagnosticadas y Corregidas

### Incidencia 1 — Rechazo `400 ValidationError` por Comas en la Etiqueta `Owner` (ELBv2 y RDS)
- **Síntoma:** Al aplicar contra AWS real, `aws_lb` y `aws_db_instance` fallan con `StatusCode: 400 ValidationError` cuando `Owner` contiene comas (ej. `join(", ", ...)`). En simulaciones con `mock_provider` el error pasa inadvertido porque no valida regex de etiquetas AWS.
- **Causa raíz:** Las APIs de ELBv2 y RDS restringen el conjunto de caracteres permitidos en valores de etiquetas, rechazando el carácter coma (`,`).
- **Corrección aplicada (`locals.tf`):** Se estandarizó `propietarios = join(" - ", local.integrantes_limpios)` y se mantuvieron valores alfanuméricos limpios en `local.tags_comunes`.
- **Verificación:** Validado contra AWS real y en `tests/ambientes.tftest.hcl` (`dev_base`).

### Incidencia 2 — Error Estático `Variables not allowed` en `lifecycle { prevent_destroy }`
- **Síntoma:** Al declarar `prevent_destroy = local.es_prod` dentro de `aws_db_instance.mysql`, `terraform validate` aborta con `Variables may not be used here`.
- **Causa raíz:** Los meta-argumentos de `lifecycle` se evalúan en tiempo de *parsing* estático antes de resolver variables, `locals` o construir el DAG.
- **Corrección aplicada (`database.tf` y `locals.tf`):** Se delegó la protección condicional a la API nativa de RDS mediante `deletion_protection = local.rds_deletion_protection` (`true` en `prod`, `false` en `dev`/`qa`/`staging`), permitiendo destruir laboratorios sin sacrificar la protección productiva.
- **Verificación:** Aserciones en `dev_base`, `staging_base` y `prod_base` dentro de `tests/ambientes.tftest.hcl`.

### Incidencia 3 — Desbordamiento de `cidrsubnet()` al Combinar VPC `/20` con Offsets Altos
- **Síntoma:** Usar offsets `idx + 21` para subredes privadas produce un error `prefix extension of 8 does not accommodate a subnet numbered 21` cuando la VPC usa un prefijo `/20` (que solo admite índices `0..15` con `newbits = 8`).
- **Causa raíz:** La suma de `newbits` (8) y el desplazamiento de `netnum` (21–23) excedía el espacio de direcciones disponible en prefijos pequeños.
- **Corrección aplicada (`variables.tf` y `locals.tf`):** Se restringió `vpc_cidr` al rango seguro `/16`–`/19` (que garantiza al menos 32 subredes `/24`) y se compactaron los desplazamientos de `cidrsubnet()` a `idx + 1` (públicas), `idx + 5` (privadas) e `idx + 9` (datos).
- **Verificación:** Casos `prod_base` y `error_cidr_invalido` en `tests/ambientes.tftest.hcl`.

### Incidencia 4 — Incompatibilidad de Zona `us-east-1e` y Portabilidad Multi-Región
- **Síntoma:** En `us-east-1`, ciertas instancias de familia `t3` fallan si caen en `us-east-1e`; sin embargo, fijar `exclude_names = ["us-east-1e"]` de forma incondicional acopla el código a una sola región.
- **Causa raíz:** El filtro de zona estaba codificado rígidamente sin evaluar `var.aws_region`.
- **Corrección aplicada (`data.tf`):** Se parametrizó dinámicamente `exclude_names = var.aws_region == "us-east-1" ? ["us-east-1e"] : []`, preservando protección en `us-east-1` y portabilidad total en `us-west-2`, `us-east-2` y `eu-west-1`.
- **Verificación:** Caso `override_instancia_y_region` (`us-west-2`) en `tests/ambientes.tftest.hcl`.

### Incidencia 5 — Error `403 AccessDenied` por SCP en `aws_s3_bucket` (AWS Academy Learner Lab)
- **Síntoma:** Con `hashicorp/aws >= 5.83` (incluido `~> 6.0`), `aws_s3_bucket` invoca automáticamente `s3:GetBucketObjectLockConfiguration`, acción denegada por la política SCP de AWS Academy Learner Lab.
- **Causa raíz:** Cambio interno en el refresco del recurso `aws_s3_bucket` en versiones recientes del proveedor AWS frente a los permisos acotados de `LabRole`.
- **Corrección aplicada (`backend-setup/main.tf`):** El aprovisionamiento y endurecimiento del bucket S3 de estado remoto (creación multi-región, versionado, cifrado `AES256`, bloqueo público y limpieza de versiones en `destroy`) se implementó mediante `terraform_data` + `aws s3api`, validado offline con `terraform validate`.
- **Verificación:** `terraform init -backend=false && terraform validate` exitoso en `backend-setup/`.
