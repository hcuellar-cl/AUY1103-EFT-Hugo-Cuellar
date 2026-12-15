# Protocolo de Gestión de Drift y Catálogo de Debugging

Este documento consolida los procedimientos operativos para **detectar y corregir discrepancias de estado (*configuration drift*)** frente al backend remoto S3 y las **técnicas sistemáticas de depuración (*debugging*)** aplicadas al proyecto.

---

## 1. Detección y Corrección de Discrepancias (*Drift*)

El *drift* ocurre cuando el estado real de un recurso en AWS diverge del estado registrado en `terraform.tfstate` (almacenado en S3) debido a cambios manuales fuera de banda desde la consola AWS, CLI o procesos externos.

### 1.1 Cambio controlado de la etiqueta del ALB Web

Se modifica únicamente la etiqueta `Name` del grupo de seguridad del ALB Web. Las reglas de red se mantienen intactas. Usar el laboratorio propio con `dev` ya desplegado, AWS CLI y `jq`. Ejecutar un bloque a la vez.

1. Confirmar el workspace `default`, el perfil DEV y un plan inicial sin cambios. Si existen diferencias, resolverlas antes del ejercicio.

```bash
terraform workspace show
terraform output resumen_ambiente
terraform plan -var-file=env/dev.tfvars
```

2. Obtener el identificador real y comprobar la etiqueta original. Con los valores del repositorio se espera `empresa-proyecto-dev-alb-web-sg`.

```bash
SG_WEB=$(terraform output -json security_group_ids | jq -r .alb_web)
aws ec2 describe-tags --filters "Name=resource-id,Values=$SG_WEB" Name=key,Values=Name --query 'Tags[].Value'
```

3. Cambiar temporalmente la etiqueta fuera de Terraform y consultar la diferencia con el estado anterior. Mantener el estado guardado sin cambios hasta la corrección.

```bash
aws ec2 create-tags --resources "$SG_WEB" --tags Key=Name,Value=eft-dev-drift
terraform plan -refresh-only -var-file=env/dev.tfvars
```

4. Preparar el plan normal de corrección y revisar que solo cambie `module.sg_alb_web.aws_security_group.this` en el lugar. Detenerse si aparecen altas, eliminaciones o cambios ajenos a la prueba.

```bash
terraform plan -var-file=env/dev.tfvars -out=drift.tfplan
terraform show drift.tfplan
```

En la [detección del 15 de diciembre](../evidencias/18_drift.png) también apareció RDS. Para distinguir los atributos observados de las acciones que se van a aplicar, consultar solo los nombres de los campos que cambiaron. El JSON completo del plan puede contener secretos.

```bash
terraform show -json drift.tfplan | jq -r '.resource_drift[] | .change as $c | .address, ($c.after | keys[] as $k | select($c.before[$k] != $c.after[$k]) | $k)'
```

El [detalle de ese plan](../evidencias/18b_detalle.png) muestra que AWS actualizó `latest_restorable_time`, la hora más reciente a la que se puede restaurar la base. La única acción propuesta fue corregir la etiqueta del grupo web. Si aparecen otros atributos o acciones, revisarlos antes de continuar.

5. Aplicar el plan revisado y consultar la etiqueta en EC2. Un nuevo plan debe indicar `No changes`.

```bash
terraform apply drift.tfplan
aws ec2 describe-tags --filters "Name=resource-id,Values=$SG_WEB" Name=key,Values=Name --query 'Tags[].Value'
terraform plan -var-file=env/dev.tfvars
```

### 1.2 Tres Técnicas de Resolución según el Caso Operativo

| Escenario de Discrepancia | Estrategia Recomendada | Comandos Exactos |
|---|---|---|
| **Cambio manual no autorizado** (regla SG extra, tag alterado) | **Reconciliar AWS hacia el código HCL** (IaC como fuente de verdad). | `terraform apply -var-file="env/dev.tfvars"` seguido de `terraform plan -var-file="env/dev.tfvars"` verificando `No changes`. |
| **Cambio legítimo realizado por emergencia** (ej. ampliación de CIDR corporativo) | **Adoptar el cambio en el estado y sincronizar el código HCL.** | 1) Actualizar `var.security_policy` en HCL.<br/>2) `terraform apply -refresh-only -var-file="env/dev.tfvars"`<br/>3) Verificar `terraform plan` con `No changes`. |
| **Recurso dañado o eliminado manualmente en AWS** | **Reconstrucción controlada o importación al estado remoto.** | Si fue borrado en consola: `terraform apply -var-file=env/dev.tfvars` lo recrea automáticamente.<br/>Si está degradado: `terraform apply -var-file=env/dev.tfvars -replace="module.servidor_estatico.aws_instance.this"`.<br/>Si existe en AWS fuera del estado: bloque `import { to = ... id = ... }` o `terraform import`. |

---

## 2. Herramientas de diagnóstico

Consultar las tablas de [validación y pruebas](RUNBOOK.md#preparación-y-pruebas), [estado y salidas](RUNBOOK.md#estado-y-salidas) y [diagnóstico](RUNBOOK.md#diagnóstico-y-cierre). Antes de investigar un error de S3 después de un reinicio, [comprobar la cuenta](RUNBOOK.md#3-preparar-o-recuperar-el-estado).

## 3. Catálogo de incidencias y casos de diagnóstico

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

### Caso 3 — Tamaño de subred con VPC /19

En una VPC `10.2.0.0/19`, la primera subred pública calculada con ocho bits adicionales resultó `10.2.0.32/27`. El segundo argumento de [cidrsubnet](https://developer.hashicorp.com/terraform/language/functions/cidrsubnet) suma bits al prefijo. El cálculo de `local.bits_subred` resta a 24 el prefijo de la VPC. Con /19 se usan cinco bits para las tres capas. La prueba `staging_red_compacta` verifica el resultado.

### Incidencia 4 — Incompatibilidad de Zona `us-east-1e` y Portabilidad Multi-Región
- **Síntoma:** En `us-east-1`, ciertas instancias de familia `t3` fallan si caen en `us-east-1e`; sin embargo, fijar `exclude_names = ["us-east-1e"]` de forma incondicional acopla el código a una sola región.
- **Causa raíz:** El filtro de zona estaba codificado rígidamente sin evaluar `var.aws_region`.
- **Corrección aplicada (`data.tf`):** Se parametrizó dinámicamente `exclude_names = var.aws_region == "us-east-1" ? ["us-east-1e"] : []`, preservando protección en `us-east-1` y la selección dinámica en otras regiones. Comprobar permisos, cuotas y la clave `vockey` antes de desplegar.
- **Verificación:** Caso `override_instancia_y_region` (`us-west-2`) en `tests/ambientes.tftest.hcl`.

### Incidencia 5 — Error `403 AccessDenied` por SCP en `aws_s3_bucket` (AWS Academy Learner Lab)
- **Síntoma:** Con `hashicorp/aws >= 5.83` (incluido `~> 6.0`), `aws_s3_bucket` invoca automáticamente `s3:GetBucketObjectLockConfiguration`, acción denegada por la política SCP de AWS Academy Learner Lab.
- **Causa raíz:** Cambio interno en el refresco del recurso `aws_s3_bucket` en versiones recientes del proveedor AWS frente a los permisos acotados de `LabRole`.
- **Corrección aplicada (`backend-setup/main.tf`):** El aprovisionamiento y endurecimiento del bucket S3 de estado remoto (creación multi-región, versionado, cifrado `AES256`, bloqueo público y limpieza de versiones en `destroy`) se implementó mediante `terraform_data` + `aws s3api`, validado offline con `terraform validate`.
- **Verificación:** `terraform init -backend=false && terraform validate` exitoso en `backend-setup/`.
