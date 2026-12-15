# Terraform en AWS Academy

**AUY1103 · Guía de laboratorio y consulta rápida**

[Comandos de Terraform](#comandos-de-terraform) · [Funciones con ejemplos](#funciones-de-terraform) · [Construcciones de HCL](#construcciones-de-hcl) · [Diagnóstico](DRIFT_Y_DEBUGGING.md) · [Arquitectura](../README.md)

> **Después de reiniciar Learner Lab**, comprobar la cuenta y la región. Si cambió la cuenta y se empieza de cero, conservar la carpeta anterior y trabajar en un clon limpio. Mantener separados el estado de `backend-setup`, `backend.hcl`, los planes y los metadatos del proyecto anterior.

| Necesito… | Ir a | Comprobación principal |
|---|---|---|
| Crear o retomar el backend | [3. Estado](#3-preparar-o-recuperar-el-estado) | Verificar cuenta y bucket antes de usar el estado. |
| Mostrar objetos nuevos | [4. Desplegar dev](#4-ejecutar-y-agregar-objetos-en-dev) · [5. Verificar](#5-verificar-servicios-y-explicar-dos-mejoras) | Cinco parámetros SSM, un grupo de logs y servicios operativos. |
| Demostrar una modificación | [6. Cambiar SSH](#6-modificar-volver-a-ejecutar-y-verificar) · [7. Comparar ambientes](#7-comparar-los-otros-tres-ambientes) | Explicar el cambio, aplicarlo en dev y obtener un plan limpio. |
| Finalizar el laboratorio | [8. Cierre manual](#8-cierre-manual) | Revisar todos los estados antes de retirar el backend. |

**Para consultar en sala** · [Pruebas](#preparación-y-pruebas) · [Workspaces](#backend-y-ambientes) · [Planes](#planes-y-cambios) · [Salidas](#estado-y-salidas) · [Drift](#diagnóstico-y-cierre) · [Nombres](#nombres-y-etiquetas) · [Perfiles](#perfiles-y-valores-opcionales) · [Colecciones](#colecciones-y-distribución) · [Redes](#redes-y-validaciones) · [Plantillas](#plantillas-y-json)

Una ejecución de `plan` describe cambios previstos. Para demostrar un despliegue se necesita además verificar los recursos reales del ambiente solicitado.

| Qué demostrar | Comando de consulta | Ejemplo |
|---|---|---|
| Pruebas con proveedores simulados | `terraform test` | [15 pruebas](../evidencias/02_pruebas.png) |
| Objetos previstos para dev | Comparar dos planes con estado local vacío, primero con SSM y CloudWatch Logs desactivados y luego con los valores predeterminados. | [Base de 41 recursos](../evidencias/05_base.png) · [Plan completo de 47](../evidencias/11_plan_dev.png) |
| Recursos administrados tras la aplicación | `terraform state list` y `terraform plan -var-file=env/dev.tfvars` | [Inventario y plan sin cambios](../evidencias/12_inventario.png) |
| Modificación real | Revisar y aplicar una vez el plan del [ejercicio de drift](DRIFT_Y_DEBUGGING.md). Verificar la etiqueta en AWS y repetir el plan. | [Aplicación y verificación](../evidencias/19_correccion.png) |

Revisar el plan completo en privado antes de aplicar. Si se filtra la salida para una captura, conservar el filtro visible. Evitar repetir una operación de escritura para rehacer una imagen. El [registro](../evidencias/REGISTRO_EVIDENCIAS.md) distingue los planes de los cambios aplicados.

## 1. Preparar la sesión

Esta guía usa Bash y Terraform en un clon nuevo fuera de Drive. En el Mac con Drive se utiliza `tfdrive .` desde el módulo correspondiente en lugar de `terraform`. Desde la raíz del repositorio, `terraform -chdir=backend-setup` se traduce como `tfdrive ./backend-setup`. Conservar el directorio de trabajo, el backend, el estado y el workspace si se retoma un despliegue. Las etapas 3 y 4 indican qué omitir en ese caso. Ejecutar un bloque a la vez. Si ya existe la carpeta de destino, elegir otro nombre. Si se retoma una sesión, omitir el clonado y comprobar la identidad antes de consultar el estado.

```bash
git clone https://github.com/hcuellar-cl/AUY1103-EFT-Hugo-Cuellar.git eft-lab-nuevo
cd eft-lab-nuevo
git diff --stat v1.0-base-ep3..HEAD
terraform version
aws --version
python3 --version
terraform fmt -check -recursive
terraform init -backend=false -lockfile=readonly
terraform validate
terraform test
```

Usar **1.10 o superior** para el [bloqueo nativo de S3](https://github.com/hashicorp/terraform/releases/tag/v1.10.0). La primera inicialización descarga dependencias. Las pruebas usan proveedores simulados. La [suite de la EFT](../tests/ambientes.tftest.hcl) contiene 15 casos. Si el directorio ya tiene el backend configurado, omitir el inicio con `-backend=false` y comprobar primero la sesión.

## 2. Comprobar identidad y región

Iniciar Learner Lab. En la terminal local, guardar el perfil temporal INI completo en un archivo privado fuera de Git. En el equipo de sala el ejemplo supone que está en la carpeta padre del clon. En el Mac se conserva en la raíz del curso, dos niveles sobre `EFT/repo`. En ese Mac se debe sustituir la primera línea por `export AWS_SHARED_CREDENTIALS_FILE="$PWD/../../credentials.env"`. Si la terminal ya tiene la sesión correcta, omitir la primera línea.

```bash
export AWS_SHARED_CREDENTIALS_FILE="$PWD/../credentials.env"
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""
aws sts get-caller-identity --query Arn --output text
aws ec2 describe-key-pairs --key-names vockey --query 'KeyPairs[].KeyName'
```

Confirmar el rol del laboratorio y la clave regional `vockey` usada por el módulo de servidores. Si aparece `ExpiredToken`, renovar la sesión y repetir STS. Mantener fuera de capturas públicas la identidad de la cuenta, la IP del operador, las credenciales, los planes y las salidas sensibles. Evitar `terraform output -json` sin filtrar.

## 3. Preparar o recuperar el estado

En un clon limpio para un laboratorio nuevo, ir directamente al [inicio del backend](#inicio-en-una-cuenta-nueva-o-reanudación-verificada).

### Si se conserva una carpeta de otra sesión

Antes de aplicar cambios, comparar la cuenta activa con la que creó la tabla de bloqueo. Ejecutar esta comprobación desde el repositorio si existe el estado local de `backend-setup`. Solo comunica la coincidencia.

```bash
python3 - <<'PYTHON'
import json
import subprocess
from pathlib import Path

archivo = Path("backend-setup/terraform.tfstate")
estado = json.loads(archivo.read_text())
cuentas = {
    instancia["attributes"]["arn"].split(":")[4]
    for recurso in estado["resources"] if recurso["type"] == "aws_dynamodb_table"
    for instancia in recurso["instances"]
}
actual = json.loads(subprocess.check_output(
    ["aws", "sts", "get-caller-identity", "--output", "json"]
))["Account"]
if not cuentas:
    raise SystemExit("Sin tabla de referencia. Verificar la cuenta original por separado.")
if cuentas != {actual}:
    raise SystemExit("Cuenta distinta. Detener el uso del estado anterior.")
print("Cuenta coincidente. Comprobar también el bucket y la tabla.")
PYTHON
```

**Si cambia la cuenta**, conservar intacta la carpeta anterior. Para recuperar el despliegue histórico se necesita acceso a la cuenta correspondiente. Para una práctica nueva en la cuenta asignada, comprobar que no haya otro despliegue de la EFT y seguir el paso 1 en un clon separado. Nunca trasladar `backend.hcl`, estados, planes ni metadatos de Terraform entre cuentas. Renovar una sesión por sí solo no recupera recursos de otra cuenta.

**Si coincide la cuenta**, verificar el bucket y la tabla antes de retomar. El bucket se crea mediante un comando asociado a `terraform_data`. Un plan que solo propone crear DynamoDB no demuestra que el bucket siga disponible.

```bash
BUCKET=$(terraform -chdir=backend-setup output -raw s3_bucket_name)
aws s3api get-bucket-versioning --bucket "$BUCKET"
TABLA=$(terraform -chdir=backend-setup output -raw dynamodb_table_name)
aws dynamodb describe-table --table-name "$TABLA" --query Table.TableStatus
```

Comprobar `Enabled` y `ACTIVE` con el perfil estándar. Si se deshabilitó DynamoDB, omitir las dos últimas líneas. Ante un recurso ausente o permisos insuficientes, investigar antes de continuar.

### Inicio en una cuenta nueva o reanudación verificada

**Solo para un laboratorio nuevo sin recursos previos**. El primer módulo guarda su propio estado local. Confirmar también que no existe un despliegue en otra estación. Revisar la creación del bucket versionado y la tabla de bloqueo antes de confirmar. Conservar ese estado hasta el cierre.

```bash
terraform -chdir=backend-setup init -lockfile=readonly
terraform -chdir=backend-setup validate
terraform -chdir=backend-setup plan
```

En un clon limpio con los valores predeterminados se esperan tres altas y cero cambios o bajas. Corresponden al sufijo aleatorio, a la creación del bucket mediante `terraform_data` y a la tabla de bloqueo. Revisar antes de confirmar.

```bash
terraform -chdir=backend-setup apply &&
  terraform -chdir=backend-setup output -raw backend_hcl_content > backend.hcl &&
  terraform init -backend-config=backend.hcl -lockfile=readonly
```

**Al retomar**, usar el mismo `backend.hcl` y el mismo estado de `backend-setup`. Si faltan, recuperar la configuración original antes de operar. Un nuevo bootstrap genera otro bucket. No aceptar una migración inesperada. El bloqueo adicional de DynamoDB está en desuso y se conserva aquí por compatibilidad con el laboratorio existente.

```bash
terraform workspace list
terraform workspace show
terraform state list
BUCKET=$(terraform -chdir=backend-setup output -raw s3_bucket_name)
aws s3api get-bucket-versioning --bucket "$BUCKET"
```

En un backend recién creado puede aparecer `No state file was found` antes del primer despliegue. Si se esperaban recursos previos, investigar esa ausencia.

Por convención, `default` corresponde a `dev` y mantiene la clave histórica `eft-plataforma/terraform.tfstate`. Los otros tres ambientes usan [estados separados en S3](https://developer.hashicorp.com/terraform/language/backend/s3) bajo `env:/<ambiente>/`. Un archivo de variables solo cambia entradas. La [precondición](../network.tf) permite cualquier perfil en `default`, por lo que hay que seleccionar el workspace antes de cambiar de ambiente. Si el workspace, el bucket o el inventario no coinciden con lo esperado, detenerse.

## 4. Ejecutar y agregar objetos en dev

**Primer despliegue con estado vacío**. Mostrar la plataforma antes de añadir los objetos de configuración y observabilidad. Revisar el plan guardado antes de ejecutarlo. Un plan guardado se aplica sin segunda confirmación.

```bash
terraform workspace select default && terraform state list
```

Solo con `default` confirmado y sin recursos previos, generar el primer plan.

```bash
terraform plan -var-file=env/dev.tfvars -var=enable_ssm_parameters=false \
  -var=enable_cloudwatch_logs=false -out=base.tfplan
```

Si el inventario estaba vacío y el plan solo crea la base esperada, continuar.

```bash
terraform apply base.tfplan && terraform output resumen_ambiente
terraform state list
```

**Segunda ejecución**. Los valores predeterminados habilitan ambos componentes. Con la base recién creada se esperan cinco recursos `aws_ssm_parameter.config` y un `aws_cloudwatch_log_group.aplicacion`, sin eliminaciones. Al retomar un `dev` completo, comenzar aquí, mantener los objetos y comprobar la idempotencia. Evitar deshabilitar recursos existentes para simular la primera etapa.

```bash
terraform plan -var-file=env/dev.tfvars -out=dev.tfplan
```

Aplicar únicamente si los cambios coinciden con la intención. Si aparece `No changes`, pasar directamente a las verificaciones.

```bash
terraform apply dev.tfplan && terraform output ssm_parameter_names
terraform output cloudwatch_log_group_name
```

## 5. Verificar servicios y explicar dos mejoras

```bash
WEB=$(terraform output -raw alb_static_dns_name)
API=$(terraform output -raw alb_backend_dns_name)
curl -fsS --retry 6 --retry-delay 5 "http://$WEB/" | grep -E 'AMBIENTE|Región|Instancia|Prefijo'
for i in 1 2 3 4 5 6; do
  curl -fsS "http://$API/" | grep -oE 'Backend-[0-9]+ de [0-9]+'
done
PREFIJO=$(terraform output -raw prefijo_recursos)
aws ssm get-parameters-by-path --path "/auy1103/$PREFIJO" --query 'Parameters[].Name'
aws logs describe-log-groups --log-group-name-prefix "/auy1103/$PREFIJO/" \
  --query 'logGroups[].[logGroupName,retentionInDays]'
aws rds describe-db-instances --db-instance-identifier "$PREFIJO-mysql" \
  --query 'DBInstances[0].[DBInstanceStatus,DBInstanceClass,MultiAZ]'
aws s3 ls "s3://$BUCKET/eft-plataforma/"
terraform plan -var-file=env/dev.tfvars
```

Esperar HTTP correcto, ambas réplicas de Docker, cinco nombres en SSM, siete días de retención, RDS en `available` y plan sin cambios. Si falta una réplica, comprobar la salud de los destinos y el arranque de Docker. El grupo de CloudWatch acredita configuración de retención. La ingesta de registros requiere una comprobación independiente.

**Comprobación directa con MySQL.** En un clon externo con Bash o zsh y `mycli` instalado, consultar el servidor con TLS. La sustitución de proceso entrega la contraseña por un descriptor sin imprimirla. Mantener desactivado el trazado de shell. La consulta confirma conexión, versión y hora del servidor.

```bash
set +x
DB=$(terraform output -raw rds_address)
mycli -h "$DB" -u adminuser -D appdb --ssl-mode on --password-file <(terraform output -raw db_password) -t -e 'SELECT DATABASE(), VERSION(), UTC_TIMESTAMP()'
```

Para probar escritura SQL en `dev`, instalar PyMySQL en un entorno virtual temporal si hace falta. `scripts/test_rds.py` crea una tabla y escribe una fila si está vacía. El script usa la contraseña del estado actual sin guardarla en un archivo de respaldo. En Drive el proceso de Python necesita recibir las salidas de `tfdrive` en su entorno, con trazado de shell desactivado.

```zsh
set +x
TF_OUT_RDS_ADDRESS="$(tfdrive . output -raw rds_address)" \
TF_OUT_DB_PASSWORD="$(tfdrive . output -raw db_password)" \
TF_OUT_PREFIJO_RECURSOS="$(tfdrive . output -raw prefijo_recursos)" \
python3 scripts/test_rds.py
```

En un clon fuera de Drive basta con `python3 scripts/test_rds.py` después de instalar PyMySQL. Una fila insertada demuestra escritura. Para acreditar restauración se necesita identificar la misma fila previa después de restaurar. El ciclo destructivo de snapshots se reserva para una petición explícita.

Explicar dos decisiones con valores evaluados desde `dev`.

```bash
terraform console -var-file=env/dev.tfvars <<< 'local.tipo_instancia'
terraform console -var-file=env/dev.tfvars <<< 'length(local.reglas_ssh_condicionales) > 0'
terraform console -var-file=env/dev.tfvars <<< 'local.subredes_privadas'
```

- **Tamaño y red.** `lookup` elige el perfil, `coalesce` da prioridad al tamaño solicitado y `contains` activa las subredes privadas y NAT en staging y prod.
- **Acceso administrativo.** El filtro `for … if` aplica la regla SSH solo a los ambientes incluidos. La política se consume en ambos grupos EC2 a través del módulo de seguridad.

## 6. Modificar, volver a ejecutar y verificar

Si el docente deja libre el cambio, deshabilitar temporalmente SSH en `dev` cuando no se dependa de esa conexión. Agregar este bloque a `env/dev.tfvars` si aún no existe. Si ya hay una política, editar solo su lista de ambientes.

```hcl
security_policy = {
  ssh_enabled_environments = []
}
```

```bash
git diff -- env/dev.tfvars
terraform fmt -check -recursive
terraform validate
terraform plan -var-file=env/dev.tfvars
```

Revisar la retirada de las entradas SSH en los dos grupos EC2 y el cambio del resumen SSM. Si aparecen reemplazos o borrados inesperados, investigar antes de confirmar.

```bash
terraform apply -var-file=env/dev.tfvars
terraform output politica_seguridad_resumen
curl -fsS "http://$WEB/" | grep AMBIENTE
terraform plan -var-file=env/dev.tfvars
```

Guardar la diferencia, `ssh_habilitado = false`, la respuesta web y el cierre sin cambios. Si el cambio era transitorio, retirar solo el bloque añadido y repetir plan, aplicación y verificación. Para el ejercicio de discrepancias, seguir [Drift y debugging](DRIFT_Y_DEBUGGING.md) desde `default`. Registrar detección, corrección y plan limpio.

## 7. Comparar los otros tres ambientes

[Tabla de comandos](#backend-y-ambientes) · [Volver al inicio](#terraform-en-aws-academy)

Ejecutar los planes sin aplicarlos. Si una selección de workspace falla, detenerse y revisar la sesión. La función comprueba el nombre activo antes de cada plan. Cuando ya existen los workspaces, se puede limitar la selección a un solo comando con `TF_WORKSPACE=qa terraform plan -var-file=env/qa.tfvars`. Usar una región alternativa solo si la sesión lo permite y el estado de staging está vacío. Mantener el backend en su región original.

```bash
plan_ambiente() {
  local ambiente="$1"
  shift
  terraform workspace select -or-create "$ambiente" &&
    test "$(terraform workspace show)" = "$ambiente" &&
    terraform plan -var-file="env/$ambiente.tfvars" "$@"
}
plan_ambiente qa
plan_ambiente qa -var='security_policy={ssh_enabled_environments=["dev","qa"],enforce_imdsv2=true}'
plan_ambiente staging
plan_ambiente staging -var=aws_region=us-west-2 \
  -var=ec2_instance_type_override=t3.medium -var=rds_instance_class_override=db.t3.medium
plan_ambiente prod
terraform workspace select default && terraform output resumen_ambiente
```

En Drive adaptar también las llamadas de la función a `tfdrive .`. Para el diagnóstico controlado, verificar que el primer plan falla específicamente por la restricción de tamaño de producción. Corregir el valor y repetir. Volver a `default` incluso si se interrumpió una prueba.

```bash
plan_ambiente prod -var=ec2_instance_type_override=t3.micro
plan_ambiente prod -var=ec2_instance_type_override=t3.small
terraform workspace select default && terraform workspace show && terraform state list
```

| Perfil | Réplicas | EC2 | Clase RDS | NAT | RDS Multi-AZ | Logs |
|---|---:|---|---|---|---|---:|
| dev | 2 | t3.micro | db.t3.micro | No | No | 7 días |
| qa | 3 | t3.micro | db.t3.micro | No | No | 14 días |
| staging | 3 | t3.small | db.t3.small | Sí | No | 30 días |
| prod | 4 | t3.small | db.t3.small | Sí | Sí | 90 días |

## 8. Cierre manual

Solo el operador autoriza y ejecuta el desmantelamiento. Revisar primero el inventario del workspace y el plan de destrucción. Si hubo una restauración, conservar sus variables durante la revisión. Evitar un `apply` preparatorio que pueda reemplazar RDS. Revisar por separado los snapshots existentes.

```bash
terraform workspace select default && terraform output resumen_ambiente &&
  terraform plan -destroy -var-file=env/dev.tfvars
```

Si corresponde retirar el laboratorio de `dev` y se verificó el inventario, ejecutar manualmente.

```bash
terraform destroy -var-file=env/dev.tfvars
terraform state list
terraform workspace list
```

Comprobar **todos** los workspaces de la lista con `terraform workspace select NOMBRE` y `terraform state list`. Un error de acceso no equivale a un inventario vacío. Si hay recursos, detener el cierre del backend. Volver a `default`. Mantener el bucket si se necesita el historial o se comparte con otro proyecto.

**Solo para retirar definitivamente un backend exclusivo y vacío**, después de resguardar las evidencias. El comando siguiente puede borrar todas las versiones del estado en S3 y la tabla de bloqueo. Ejecutarlo manualmente y por separado.

```bash
terraform -chdir=backend-setup destroy
```

En Drive, desde el repositorio, el equivalente para ese último paso es `tfdrive ./backend-setup destroy`. Al cerrar la sesión retirar del equipo compartido credenciales, planes, cachés de contraseña y archivos privados de esta práctica. Conservar de forma segura cualquier estado que siga en uso.

---

## Comandos de Terraform

Cada fila resuelve una tarea puntual. Para desplegar desde cero, seguir el [procedimiento de laboratorio](#1-preparar-la-sesión) en orden. Los ejemplos se ejecutan en la raíz del repositorio con Terraform ≥ 1.10. En Drive se sustituye `terraform` por `tfdrive .` y `terraform -chdir=backend-setup` por `tfdrive ./backend-setup`.

### Preparación y pruebas

| Tarea | Comando | Qué comprobar |
|---|---|---|
| Versión | `terraform version` | El backend generado usa [bloqueo nativo de S3](https://github.com/hashicorp/terraform/releases/tag/v1.10.0). |
| Ayuda | `terraform plan -help` | Consultar opciones de la versión instalada. |
| Formato | `terraform fmt -check -recursive` | Sin salida y código 0 si el formato es correcto. |
| Corregir formato | `terraform fmt -recursive` | Reescribe archivos. Revisar los cambios con `git diff`. |
| Dependencias en clon nuevo | `terraform init -backend=false -lockfile=readonly` | Descarga módulos y proveedores sin configurar el estado remoto. |
| Proveedores | `terraform providers` | Ver qué módulos requieren AWS, HTTP y Random. |
| Validación | `terraform validate` | Detecta errores de sintaxis, tipos y referencias. Los permisos se comprueban al consultar AWS. |
| Pruebas | `terraform test` | El [archivo de pruebas](../tests/ambientes.tftest.hcl) usa planes simulados y rechazos esperados. |
| Diagnóstico de pruebas | `terraform test -filter=tests/ambientes.tftest.hcl -verbose` | Inspeccionar el plan de cada caso y la condición que falló. |

### Backend y ambientes

| Tarea | Comando | Resultado o condición |
|---|---|---|
| Preparar el módulo de estado | `terraform -chdir=backend-setup init -lockfile=readonly` | Estado local independiente del de la aplicación. |
| Validarlo | `terraform -chdir=backend-setup validate` | Revisar el módulo antes de planificar. |
| Prever altas | `terraform -chdir=backend-setup plan` | En una cuenta nueva y con el perfil estándar se esperan tres altas. |
| Crear el backend | `terraform -chdir=backend-setup apply` | **Modifica AWS.** Confirmar cuenta y plan en el [paso 3](#3-preparar-o-recuperar-el-estado). |
| Obtener la configuración | `terraform -chdir=backend-setup output -raw backend_hcl_content > backend.hcl` | Solo en un clon nuevo. La redirección sobrescribe el archivo. |
| Conectar S3 | `terraform init -backend-config=backend.hcl -lockfile=readonly` | Verificar bucket, región y clave antes de usar el estado. |
| Ver estados | `terraform workspace list` | El asterisco identifica el activo. |
| Confirmar selección | `terraform workspace show` | `default` para dev por convención. Para el resto debe coincidir con el perfil. |
| Cambiar a QA | `terraform workspace select -or-create qa` | Selecciona QA o crea un estado vacío. Repetir con `staging` o `prod` según corresponda. |
| Volver a dev | `terraform workspace select default` | Confirmar la selección antes de aplicar o retirar recursos. |

### Planes y cambios

| Tarea | Comando | Interpretación |
|---|---|---|
| Comparar con AWS | `terraform plan -var-file=env/dev.tfvars` | `+` crea, `~` actualiza, `-` elimina y `-/+` o `+/-` reemplaza. |
| Cambiar tamaño | `terraform plan -var-file=env/dev.tfvars -var=ec2_instance_type_override=t3.small` | Revisar reemplazos de EC2 por cambios en `user_data`. |
| Ajustar acceso | `terraform plan -var-file=env/dev.tfvars -var='security_policy={ssh_enabled_environments=[]}'` | Prever la retirada de SSH y la actualización del resumen en SSM. |
| Cambiar región | `terraform plan -var-file=env/staging.tfvars -var=aws_region=us-west-2` | Solo con el workspace `staging` vacío y una región permitida. |
| Guardar un plan | `terraform plan -var-file=env/dev.tfvars -out=dev.tfplan` | Mantener el archivo fuera de Git. Puede contener secretos. |
| Revisarlo | `terraform show dev.tfplan` | Comprobar direcciones, cantidades y sustituciones. |
| Ejecutar el plan revisado | `terraform apply dev.tfplan` | **Modifica AWS sin pedir otra confirmación.** Si cambiaron las entradas, generar un plan nuevo. |
| Aplicar de forma interactiva | `terraform apply -var-file=env/dev.tfvars` | Calcula otro plan y solicita confirmación. |
| Verificar idempotencia | `terraform plan -var-file=env/dev.tfvars -detailed-exitcode` | Consultar el código de salida del proceso. `0` sin cambios, `1` error, `2` diferencias. |

### Estado y salidas

| Consulta | Comando | Para qué sirve |
|---|---|---|
| Inventario | `terraform state list` | Enumerar direcciones del estado seleccionado. |
| Módulo VPC | `terraform state list module.vpc` | Filtrar las direcciones de la red. |
| Recurso individual | `terraform state show 'module.vpc.aws_vpc.this[0]'` | Inspeccionar una dirección concreta que figure en la lista. Las comillas protegen los corchetes en zsh. |
| Resumen | `terraform output resumen_ambiente` | Comprobar región, tipos, réplicas y NAT del último estado. |
| Política | `terraform output politica_seguridad_resumen` | Confirmar SSH, IMDSv2 y acceso del operador a RDS. |
| DNS | `terraform output -raw alb_static_dns_name` | Obtener el host web. Para Docker usar `alb_backend_dns_name`. |
| Grupos de seguridad | `terraform output -json security_group_ids` | Obtener solo el mapa de SG para el [ejercicio de drift](DRIFT_Y_DEBUGGING.md). |
| Objetos nuevos | `terraform output ssm_parameter_names` | Contar cinco parámetros. Consultar el grupo con `terraform output cloudwatch_log_group_name`. |
| Otras salidas | `terraform output` | Ver subredes, réplicas, RDS y estado del snapshot. Mantener privados los datos identificables. |

También se pueden consultar salidas individuales con `terraform output NOMBRE`. Los nombres corresponden a [outputs.tf](../outputs.tf).

| Tema | Salidas | Qué revisar |
|---|---|---|
| Identidad | `prefijo_recursos`, `region_activa`, `resumen_ambiente` | Entorno y región antes de intervenir. |
| Red | `mapa_zonas_subredes_publicas`, `subredes_datos_cidr`, `nat_gateway_estado` | Distribución por zona y presencia de NAT. |
| Acceso | `politica_seguridad_resumen`, `security_group_ids` | Reglas efectivas y grupo de cada capa. |
| Servicios | `alb_static_dns_name`, `alb_backend_dns_name`, `backends_desplegados` | Destinos HTTP y nodos previstos. |
| RDS | `rds_address`, `rds_endpoint`, `rds_snapshot_final` | Host, conexión con puerto y política de copia final. Confirmar en AWS si existe el respaldo. |
| Operación | `ssm_parameter_names`, `cloudwatch_log_group_name` | Nombres de los objetos de configuración y observabilidad. |
| Contraseña | `db_password` | Salida sensible reservada al verificador SQL. Evitar mostrarla o incluirla en capturas. |

### Diagnóstico y cierre

| Tarea | Comando | Efecto |
|---|---|---|
| Evaluar HCL | `terraform console -var-file=env/dev.tfvars` | Probar las [funciones](#funciones-de-terraform) y salir con `exit` antes del siguiente plan. |
| Dependencias | `terraform graph` | Generar el grafo en formato DOT. |
| Registro temporal | `TF_LOG=DEBUG TF_LOG_PATH=terraform.log terraform plan -var-file=env/dev.tfvars` | Buscar el error del proveedor. El registro puede contener datos sensibles. |
| Detectar discrepancias | `terraform plan -refresh-only -var-file=env/dev.tfvars` | Comparar AWS con el estado guardado sin persistir la actualización. |
| Aceptar un cambio externo | `terraform apply -refresh-only -var-file=env/dev.tfvars` | **Actualiza el estado.** Alinear también el HCL y revisar un plan normal. |
| Revertir un cambio externo | `terraform apply -var-file=env/dev.tfvars` | **Modifica AWS.** Revisar que el plan normal solo proponga la corrección prevista. |
| Estudiar un reemplazo | `terraform plan -var-file=env/dev.tfvars -replace=module.servidor_estatico.aws_instance.this` | Examinar dependencias e interrupciones antes de decidir. |
| Incorporar un recurso existente | `terraform import -var-file=env/dev.tfvars 'module.vpc.aws_vpc.this[0]' ID_VPC` | **Modifica el estado.** Ejemplo de recuperación. Sustituir `ID_VPC` solo si el recurso corresponde al código y falta en el estado correcto. |
| Prever el cierre | `terraform plan -destroy -var-file=env/dev.tfvars` | Revisar las bajas antes del [cierre manual](#8-cierre-manual). |
| Retirar dev | `terraform destroy -var-file=env/dev.tfvars` | **Destructivo y manual.** Solo en `default` con inventario confirmado. |
| Retirar el backend | `terraform -chdir=backend-setup destroy` | **Destructivo y manual.** Puede borrar todas las versiones del estado. Revisar primero cada workspace y la exclusividad del bucket. |

Referencias de HashiCorp sobre la [CLI](https://developer.hashicorp.com/terraform/cli/commands), los [planes](https://developer.hashicorp.com/terraform/cli/commands/plan), la [aplicación de cambios](https://developer.hashicorp.com/terraform/cli/commands/apply) y la [selección de workspace](https://developer.hashicorp.com/terraform/cli/commands/workspace/select).

[Volver al inicio](#terraform-en-aws-academy)

## Funciones de Terraform

En `default`, abrir `terraform console -var-file=env/dev.tfvars` desde la raíz. Copiar una expresión por vez y salir con `exit`. Los ejemplos usan valores de muestra para que el resultado sea reproducible. La última columna explica cómo se aplica la función al proyecto. Consultar el [catálogo de HashiCorp](https://developer.hashicorp.com/terraform/language/functions) y la [consola interactiva](https://developer.hashicorp.com/terraform/cli/commands/console).

### Nombres y etiquetas

Ver [locals.tf](../locals.tf) y [backend-setup/main.tf](../backend-setup/main.tf).

| Expresión | Resultado | Aplicación |
|---|---|---|
| `trimspace("  dev  ")` | `"dev"` | Elimina espacios y saltos de línea de los extremos. También limpia la IP recibida por HTTP. |
| `lower("EMPRESA")` | `"empresa"` | Normaliza el prefijo de los recursos. |
| `upper("qa")` | `"QA"` | Forma la etiqueta `Environment`. |
| `title("hugo cuellar")` | `"Hugo Cuellar"` | Presenta el nombre del responsable. |
| `replace("mi empresa", " ", "-")` | `"mi-empresa"` | Sustituye espacios en nombres. |
| `format("%s-backend-%02d", "dev", 2)` | `"dev-backend-02"` | Numera las réplicas con dos dígitos. |
| `substr("empresa-dev", 0, 7)` | `"empresa"` | Recorta nombres de ALB y grupos de destino. |
| `sha1("abc")` | `"a9993e364706816aba3e25717850c26c9cd0d89d"` | Identifica el prefijo largo con ocho caracteres del hash para conservar el sufijo del servicio. |
| `endswith("web-", "-")` | `true` | Comprueba el último carácter en la prueba de nombres largos. |
| `join(" - ", ["Ana", "Luis"])` | `"Ana - Luis"` | Combina los responsables en la etiqueta `Owner`. |

Al personalizar `empresa` o `proyecto`, comparar `local.alb_web_name` con `local.alb_api_name` y `local.tg_web_name` con `local.tg_api_name`. La función de recorte reserva espacio para el sufijo que distingue cada servicio.

### Perfiles y valores opcionales

Ver [locals.tf](../locals.tf), [outputs.tf](../outputs.tf) y [observability.tf](../observability.tf).

| Expresión | Resultado | Aplicación |
|---|---|---|
| `lookup({dev=2, qa=3}, "qa", 0)` | `3` | Busca el perfil o devuelve el valor de respaldo si falta la clave. |
| `coalesce(null, "", "t3.micro")` | `"t3.micro"` | Elige la primera cadena con valor. El tamaño explícito tiene prioridad sobre el perfil. |
| `try([][0], "ausente")` | `"ausente"` | Usa la alternativa ante un error de evaluación, como un índice inexistente. |
| `merge({Tier="edge"}, {Tier="data"})` | `{"Tier":"data"}` | Combina etiquetas. La última definición de una clave prevalece. |
| `keys({qa=3, dev=2})` | `["dev","qa"]` | Enumera ambientes por clave en orden lexicográfico. |
| `values({qa=3, dev=2})` | `[2,3]` | Obtiene los perfiles en el mismo orden de sus claves. |
| `contains(["staging", "prod"], "dev")` | `false` | Decide si se crean NAT y subredes privadas. |
| `length(["a", "b"])` | `2` | Cuenta zonas o subredes disponibles. |

### Colecciones y distribución

Ver [network.tf](../network.tf), [compute.tf](../compute.tf) y [security.tf](../security.tf).

| Expresión | Resultado | Aplicación |
|---|---|---|
| `sort(["b", "a"])` | `["a","b"]` | Ordena las zonas disponibles antes de seleccionar. |
| `slice(["a","b","c"], 0, 2)` | `["a","b"]` | Toma las dos primeras zonas. El extremo final queda excluido. |
| `range(3)` | `[0,1,2]` | Genera índices para las subredes. |
| `index(["a","b"], "b")` | `1` | Identifica la posición de una zona en la lista. |
| `zipmap(["a","b"], [1,2])` | `{"a":1,"b":2}` | Asocia cada zona con su CIDR público. |
| `distinct([80,443,80])` | `[80,443]` | Elimina duplicados y conserva la primera aparición. |
| `concat(["operador"], ["oficina"])` | `["operador","oficina"]` | Une la lista del operador con los orígenes SSH adicionales. |
| `flatten([[80], [], [22]])` | `[80,22]` | Reúne reglas fijas y condicionales en una lista. |

### Redes y validaciones

Ver [variables.tf](../variables.tf) y [modules/seguridad/variables.tf](../modules/seguridad/variables.tf).

| Expresión | Resultado | Aplicación |
|---|---|---|
| `cidrsubnet("10.0.0.0/16", 8, 1)` | `"10.0.1.0/24"` | Primera subred pública de dev. El segundo argumento añade bits al prefijo. |
| `split("/", "10.2.0.0/19")` | `["10.2.0.0","19"]` | Separa la dirección del prefijo. |
| `tonumber("19")` | `19` | Convierte el largo del prefijo para restarlo a 24. |
| `cidrhost("10.0.0.0/16", 1)` | `"10.0.0.1"` | Calcula la dirección de índice 1 dentro del bloque. |
| `cidrnetmask("10.0.0.0/16")` | `"255.255.0.0"` | Obtiene la máscara IPv4. |
| `regex("^t3[.]", "t3.small")` | `"t3."` | Extrae una coincidencia. Una entrada sin coincidencia produce un error. |
| `can(cidrhost("invalido", 0))` | `false` | Convierte un error de evaluación en un resultado booleano. |
| `alltrue([true, false])` | `false` | Exige que todas las reglas superen la validación. |

Los cuatro archivos de `env/` usan VPC `/16`. Con los ocho bits adicionales de [`cidrsubnet`](https://developer.hashicorp.com/terraform/language/functions/cidrsubnet), las subredes resultan `/24`. Una VPC `/19` usa cinco bits adicionales para conservar las subredes `/24`.

### Plantillas y JSON

| Expresión | Resultado | Aplicación |
|---|---|---|
| `jsonencode({backends=2})` | `"{\"backends\":2}"` | Convierte el resumen operativo en una cadena JSON para SSM. |
| `templatefile("templates/static_web.sh.tftpl", {ambiente="DEV", region="us-east-1", instance_type="t3.micro", prefijo="empresa-proyecto-dev", integrantes="Hugo Cuellar", proyecto="Proyecto"})` | Texto del script de Apache | Rellena la [plantilla web](../templates/static_web.sh.tftpl) sin ejecutar el script. El módulo de cómputo también renderiza la [plantilla Docker](../templates/backend_docker.sh.tftpl). |

### Construcciones de HCL

| Elemento | Uso concreto | Dónde verlo |
|---|---|---|
| `variable`, `locals`, `output` | Recibir `environment`, calcular `tipo_instancia` y mostrar `resumen_ambiente`. | [Entradas](../variables.tf), [cálculos](../locals.tf) y [salidas](../outputs.tf) |
| `list`, `map`, `object` y `optional` | Definir tipos y atributos opcionales de la política de seguridad. | [Variables de seguridad](../modules/seguridad/variables.tf) |
| `data`, `resource` y `module` | Consultar la AMI, gestionar recursos y reutilizar el módulo VPC del Registry. | [Consultas](../data.tf) y [red](../network.tf) |
| `condición ? valor1 : valor2` | Activar protección de RDS en producción. | [Perfiles](../locals.tf) |
| `for … if` y `dynamic` | Filtrar las reglas SSH por ambiente y generar bloques de ingreso. | [Reglas](../locals.tf) y [módulo de seguridad](../modules/seguridad/main.tf) |
| `count` y `count.index` | Multiplicar los nodos Docker y distribuirlos entre subredes con el operador de resto `%`. | [Cómputo](../compute.tf) |
| `for_each`, `each.key` y `each.value` | Identificar cada parámetro SSM por nombre para mantener estable su dirección. | [Configuración](../observability.tf) |
| `depends_on` y `lifecycle` | Ordenar dependencias explícitas y controlar reemplazos. | [Base de datos](../database.tf) y [balanceadores](../load_balancers.tf) |
| `validation`, `precondition` y `postcondition` | Rechazar entradas inválidas, comprobar el ambiente y validar la arquitectura de la AMI. | [Entradas](../variables.tf), [red](../network.tf) y [AMI](../data.tf) |
| `mock_provider`, `assert` y `expect_failures` | Simular consultas, comprobar propiedades y verificar rechazos esperados. | [Pruebas](../tests/ambientes.tftest.hcl) |

[Volver al inicio](#terraform-en-aws-academy) · [Comandos](#comandos-de-terraform) · [Procedimiento](#1-preparar-la-sesión)
