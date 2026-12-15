# Plataforma Multi-Ambiente Parametrizada en AWS con Terraform — AUY1103

Repositorio del portafolio de Infraestructura como Código (IaC) en **Amazon Web Services (AWS)** desarrollado por **Hugo Cuellar** para la asignatura **Infraestructura como Código I (AUY1103)**, Duoc UC.

A partir de una única base de código modular en HCL, la solución aprovisiona, escala, protege y desmantela de forma declarativa una arquitectura web de tres capas con observabilidad y estado remoto en **cuatro perfiles de despliegue** (`dev`, `qa`, `staging` y `prod`), parametrizando tamaños de instancia EC2/RDS, regiones AWS y políticas de seguridad.

---

## 1. Resumen Ejecutivo y Arquitectura

[Guía de laboratorio](docs/RUNBOOK.md) · [Comandos](docs/RUNBOOK.md#comandos-de-terraform) · [Funciones](docs/RUNBOOK.md#funciones-de-terraform) · [Construcciones de HCL](docs/RUNBOOK.md#construcciones-de-hcl)

**Recomendación operativa.** Usar Terraform ≥ 1.10 para el bloqueo nativo de S3. El despliegue registrado corresponde a `dev` en el workspace `default`. Para comparar `qa`, `staging` y `prod`, seleccionar el workspace de igual nombre antes de planificar. Cada archivo de variables configura el perfil y cada workspace separa el estado.

La plataforma descompone la infraestructura en capas coherentes y reutilizables:

- **Estado remoto íntegro (`backend-setup/` + `backend.tf`):** almacenamiento centralizado del archivo `terraform.tfstate` en Amazon S3 con versionado, cifrado `AES256`, bloqueo total de acceso público y bloqueo concurrente (*state locking* mediante `use_lockfile = true` nativo en Terraform ≥ 1.10 y tabla Amazon DynamoDB opcional).
- **Red perimetral (`terraform-aws-modules/vpc/aws 5.21.0`):** VPC parametrizada con cálculo automático de subredes públicas, privadas y de datos mediante `cidrsubnet()`, selección dinámica de zonas de disponibilidad y NAT Gateway condicional para `staging` y `prod`.
- **Seguridad modular (`./modules/seguridad`):** refactorización de los 5 grupos de seguridad de la plataforma en un módulo local declarativo alimentado por `var.security_policy` y bloques `dynamic`.
- **Cómputo escalable (`./modules/servidor`):** instancia EC2 para sitio web estático (Apache2) y `N` nodos backend Docker (Nginx en contenedor) distribuidos entre zonas de disponibilidad, todos con volumen raíz EBS `gp3` cifrado e IMDSv2 configurable.
- **Balanceo de carga:** dos Application Load Balancers públicos (`web` y `api`) con nombres acotados a ≤ 32 caracteres (`substr()` + `sha1()`).
- **Persistencia relacional (`database.tf`):** Amazon RDS MySQL 8.0 condicional con cifrado en reposo, alta disponibilidad Multi-AZ y `deletion_protection` en `prod`, retención diferenciada de copias de seguridad y ciclo declarativo de respaldo/restauración desde snapshot final.
- **Observabilidad y configuración (`observability.tf`):** CloudWatch Log Group con retención por ambiente (`7 / 14 / 30 / 90` días) y publicación de parámetros operativos en AWS Systems Manager Parameter Store.

![Arquitectura Multi-Ambiente Parametrizada en AWS](docs/arquitectura_eft.png)

*(Archivo fuente editable en formato draw.io: [docs/arquitectura_eft.drawio.xml](docs/arquitectura_eft.drawio.xml)).*

---

## 2. Estructura del Repositorio y Evolución en Git

El historial de Git preserva de forma trazable la transición desde el portafolio base hasta la versión optimizada:

- **Etiqueta `v1.0-base-ep3`:** base funcional individualizada de 3 ambientes (`dev`, `qa`, `prod`).
- **Etiqueta `v2.0-eft-final`:** arquitectura refactorizada por dominio con backend remoto S3, módulo `./modules/seguridad`, 4 ambientes (`staging`), parametrización de instancias/regiones/seguridad, nuevos objetos (SSM, CloudWatch, EBS `gp3` cifrado) y suite de 12 pruebas declarativas con `terraform test`.

```text
.
├── backend-setup/                  # Bootstrap independiente del backend remoto S3 + locking
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   └── README.md
├── docs/                           # Diagrama de arquitectura (draw.io/PNG) y runbooks operativos
│   ├── arquitectura_eft.drawio.xml
│   ├── arquitectura_eft.png
│   ├── DRIFT_Y_DEBUGGING.md
│   └── RUNBOOK.md
├── env/                            # Perfiles declarativos para los 4 ambientes
│   ├── dev.tfvars
│   ├── qa.tfvars
│   ├── staging.tfvars
│   └── prod.tfvars
├── modules/
│   ├── seguridad/                  # Módulo local refactorizado para los 5 Security Groups
│   └── servidor/                   # Módulo local EC2 + EBS gp3 cifrado + IMDSv2
├── scripts/
│   └── test_rds.py                 # Verificador de conectividad y persistencia en RDS MySQL
├── templates/
│   ├── static_web.sh.tftpl         # User data Apache2 parametrizado con templatefile()
│   └── backend_docker.sh.tftpl     # User data Docker Nginx parametrizado con templatefile()
├── tests/
│   └── ambientes.tftest.hcl        # 15 pruebas offline con mock_provider (0 costo)
├── backend.tf                      # Declaración parcial de backend "s3" {}
├── backend.hcl.example             # Plantilla de configuración remota (sin secretos)
├── terraform.tf                    # Versiones fijadas de Terraform y proveedores
├── providers.tf                    # Proveedor AWS parametrizado + default_tags
├── data.tf                         # 6 data sources (AZs, region, caller, partition, AMI, IP)
├── variables.tf                    # Variables de entrada con bloques validation
├── locals.tf                       # Matriz de 4 ambientes y transformaciones built-in
├── network.tf                      # Módulo VPC del Registry + salvaguardas precondition
├── security.tf                     # Invocaciones del módulo local ./modules/seguridad
├── compute.tf                      # Invocaciones del módulo local ./modules/servidor
├── load_balancers.tf               # ALBs, Target Groups, Listeners y Attachments
├── database.tf                     # RDS MySQL 8.0 condicional y persistencia por snapshot
├── observability.tf                # CloudWatch Log Group y AWS SSM Parameter Store
└── outputs.tf                      # Salidas protegidas con try()
```

---

## 3. Comandos Clave y Control del Ciclo de Vida

El flujo de laboratorio comienza con `fmt`, `init`, `validate` y `test`. Después se contrasta el plan con el inventario del workspace y se revisan los cambios antes de aplicar. Un segundo plan permite confirmar la convergencia. La [tabla de comandos](docs/RUNBOOK.md#comandos-de-terraform) incluye las variantes de diagnóstico y cierre manual.

### Salvaguardas de Ciclo de Vida Implementadas

1. **Bloques `validation` en `variables.tf`:** rechazan ambientes, regiones, CIDRs (`/16`–`/19`), tipos de instancia EC2/RDS y puertos ALB inválidos antes de iniciar el plan.
2. **Bloques `precondition` en `network.tf` y `./modules/`:** validan los workspaces con nombre contra `var.environment` (el workspace `default` admite cualquier perfil, por lo que se reserva para `dev` por convención), prohíben `t3.micro` o `db.t3.micro` en `prod`, bloquean reglas SSH abiertas (`0.0.0.0/0`) en `staging`/`prod` y verifican suficiencia de AZs.
3. **Bloque `postcondition` en `data.tf`:** verifica que la AMI Ubuntu 24.04 LTS resuelta dinámicamente en cualquier región tenga arquitectura `x86_64`.
4. **`create_before_destroy = true` y `user_data_replace_on_change = true`:** ordenan la sustitución de grupos y reemplazan EC2 ante cambios de `user_data`. Revisar posibles colisiones con nombres existentes y el impacto en los destinos.
5. **Protección condicional en RDS (`deletion_protection = local.rds_deletion_protection`):** resuelve la limitación estática de `lifecycle { prevent_destroy }` (que no admite variables ni expresiones), blindando `prod` a nivel de API RDS mientras permite destruir `dev`, `qa` y `staging`.

---

## 4. Backend Remoto S3 y Bloqueo de Estado

El estado se almacena fuera del equipo local mediante `backend "s3" {}` (configuración parcial en [backend.tf](backend.tf)), evitando colisiones y pérdida de sincronización:

1. **Aprovisionar el bootstrap (`backend-setup/`):** crea un bucket S3 con **Versioning habilitado**, **cifrado SSE-AES256**, **Public Access Block** completo (implementado con `terraform_data` + `aws s3api` para compatibilidad con las políticas SCP de AWS Academy Learner Lab bajo `hashicorp/aws ~> 6.0`) y una tabla **Amazon DynamoDB** (`LockID`, `PAY_PER_REQUEST`) para *state locking*.
2. **Vincular el estado al módulo raíz.** El [procedimiento del backend](docs/RUNBOOK.md#3-preparar-o-recuperar-el-estado) distingue el arranque en un laboratorio nuevo de la recuperación del estado previo. El archivo `backend.hcl` se genera localmente y queda excluido de Git.

---

## 5. Selección e Integración de Módulos (Registro Público y Locales)

### 5.1 Evaluación del Módulo del Registro Público de Terraform

Para la capa de red se seleccionó **`terraform-aws-modules/vpc/aws`** (versión exacta `5.21.0` en `network.tf`) aplicando criterios formales de confiabilidad:

| Criterio de Calidad | Evaluación de `terraform-aws-modules/vpc/aws` |
|---|---|
| **Namespace y verificación** | Módulo comunitario de [terraform-aws-modules en el Registry](https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/5.21.0). |
| **Adopción y soporte** | Dispone de ejemplos de red pública, privada y de datos para contrastar las entradas del proyecto. |
| **Mantenimiento y compatibilidad** | Compatibilidad probada con `hashicorp/aws ~> 6.0` y soporte nativo para subredes públicas, privadas, de datos y `single_nat_gateway`. |
| **Fijación de versión (*version pinning*)** | La versión del módulo se fija en HCL. El [archivo de bloqueo](https://developer.hashicorp.com/terraform/language/files/dependency-lock) registra versiones y sumas de proveedores. |
| **Abstracción y claridad** | Encapsula VPC, Internet Gateway, tablas de rutas, asociaciones, subredes multi-AZ, `db_subnet_group`, EIP y NAT Gateway en ~25 líneas declarativas. |

### 5.2 Módulos Locales Reutilizables

- **`./modules/seguridad` ([modules/seguridad/README.md](modules/seguridad/README.md)):** refactoriza los 5 Security Groups (`sg_alb_web`, `sg_alb_api`, `sg_ec2_web`, `sg_ec2_backend` y `sg_rds` condicional) mediante bloques `dynamic "ingress"` / `dynamic "egress"`, validaciones de puertos/protocolos y precondiciones de origen.
- **`./modules/servidor` ([modules/servidor/README.md](modules/servidor/README.md)):** estandariza las instancias EC2 (sitio estático y `count` réplicas backend Docker), integrando volumen raíz EBS `gp3` cifrado, refuerzo IMDSv2 configurable y validación de familias EC2.

---

## 6. Matriz de los Cuatro Ambientes y Parametrización

Todos los ambientes comparten exactamente el mismo código HCL, variando únicamente los archivos en `env/*.tfvars` y las sobrescrituras opcionales en tiempo de ejecución:

| Parámetro | `dev` | `qa` | `staging` | `prod` | Expresión HCL (`locals.tf`) |
|---|---|---|---|---|---|
| **`vpc_cidr` por defecto** | `10.0.0.0/16` | `10.1.0.0/16` | `10.2.0.0/16` | `10.3.0.0/16` | `env/<env>.tfvars` + `cidrsubnet()` |
| **Backends Docker (`count`)** | `2` | `3` | `3` | `4` | `lookup(local.config_ambiente, "backends", 2)` |
| **Tipo EC2 (parametrizable)** | `t3.micro` | `t3.micro` | `t3.small` | `t3.small` | `coalesce(var.ec2_instance_type_override, ...)` |
| **Clase RDS (parametrizable)** | `db.t3.micro` | `db.t3.micro` | `db.t3.small` | `db.t3.small` | `coalesce(var.rds_instance_class_override, ...)` |
| **Zonas de Disponibilidad** | `2` | `2` | `2` | `3` | `slice(sort(data.aws_availability_zones...), 0, var.cantidad_zonas)` |
| **Subredes Privadas + NAT GW** | No | No | Sí (`1 NAT`) | Sí (`1 NAT`) | `local.requiere_nat = contains(["staging", "prod"], var.environment)` |
| **RDS Multi-AZ** | `false` | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **`deletion_protection` RDS** | `false` | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **Retención Backups RDS** | `1` día | `3` días | `5` días | `7` días | `lookup(local.config_ambiente, "backup_retention", 1)` |
| **Snapshot Final RDS** | Según `conservar_datos` | Sí | Sí | Sí | `!(contains(["qa", "staging", "prod"], var.environment) \|\| var.conservar_datos)` |
| **Retención CloudWatch Logs** | `7` días | `14` días | `30` días | `90` días | `lookup(local.config_ambiente, "log_retention_days", 7)` |
| **SSH administrativo (:22)** | Sí (IP operador) | No | No | No | `var.security_policy` + filtro `for ... if contains(...)` |
| **Acceso operador a RDS** | Sí | No | No | No | `var.security_policy.allow_operator_rds_access` |

La [comparación por ambiente](docs/RUNBOOK.md#7-comparar-los-otros-tres-ambientes) muestra los cambios de tamaño, región y política de acceso en workspaces separados.

---

## 7. Catálogo de Funciones Internas (*Built-in*)

Las [tablas de funciones](docs/RUNBOOK.md#funciones-de-terraform) incluyen una expresión, su resultado y su uso en el proyecto. En [locals.tf](locals.tf), `lookup` resuelve el perfil y `coalesce` prioriza el tamaño solicitado. En [security.tf](security.tf), `flatten` reúne las reglas fijas y las condicionales antes de enviarlas al módulo de seguridad.

---

## 8. Gestión de *Drift*, *Debugging* y Pruebas Declarativas

- **Guía paso a paso de despliegue y validación en laboratorio:** [docs/RUNBOOK.md](docs/RUNBOOK.md).
- **Protocolo de *drift* y catálogo de 5 casos de *debugging*:** [docs/DRIFT_Y_DEBUGGING.md](docs/DRIFT_Y_DEBUGGING.md).
- **Suite declarativa offline** en [tests/ambientes.tftest.hcl](tests/ambientes.tftest.hcl). Los 15 escenarios cubren una VPC /19, nombres largos, el arranque sin SSM ni CloudWatch, los cuatro perfiles, cambios de tamaño, región y seguridad, restauración declarativa y cinco rechazos esperados.

---

## 9. Evidencias de despliegue en AWS Academy

El 15 de diciembre de 2026 se verificaron los **47 recursos administrados de dev** en `us-east-1` con el workspace `default` y el backend S3. Se corrigió una etiqueta con Terraform y el plan posterior confirmó `No changes`.

Los planes con estado local vacío permiten comparar la base de 41 recursos con la configuración completa de 47. Ninguno de esos planes se aplicó. El [registro de evidencias](evidencias/REGISTRO_EVIDENCIAS.md) identifica las pruebas simuladas, los planes y las operaciones en AWS, con horas UTC y sumas de integridad.

### Pruebas y ejecución en dev

| 15 pruebas con proveedores simulados | Corrección de la etiqueta en AWS |
|---|---|
| ![Pruebas declarativas](evidencias/02_pruebas.png) | ![Corrección y verificación en AWS](evidencias/19_correccion.png) |

### Capturas por operación

| Abrir imagen original | Resultado |
|---|---|
| [01 · Validación de ambos módulos](evidencias/01_validacion.png) | Terraform 1.17.3, formato recursivo y validación del módulo principal y del bootstrap. |
| [02 · Pruebas declarativas](evidencias/02_pruebas.png) | 15 casos aprobados y cero fallos con proveedores simulados. Los planes de esta suite no crean recursos en AWS. |
| [03 · Estado del bootstrap](evidencias/03_backend.png) | Tres direcciones locales, versionado de S3 habilitado y cuatro controles de acceso público activos. |
| [04 · Cifrado y bloqueo](evidencias/04_bloqueo.png) | El backend usa la clave eft-plataforma/terraform.tfstate y el bloqueo nativo de S3. DynamoDB figura como ACTIVE y el cifrado predeterminado es AES256. |
| [05 · Plan base de dev desde cero](evidencias/05_base.png) | Un workspace local vacío prevé 41 altas sin SSM ni CloudWatch Logs. No se aplicó este plan. |
| [06 · Salud de EC2](evidencias/06_ec2.png) | Una instancia web y dos nodos Docker t3.micro en dos zonas. Las comprobaciones de instancia y sistema figuran en estado ok. |
| [07 · Comparación de ambientes](evidencias/07_ambientes.png) | Con estados locales vacíos se prevén 49 altas en QA, 56 en staging y 65 en prod. Los tres planes quedaron sin aplicar. |
| [08 · Parámetros de tamaño, región y acceso](evidencias/08_overrides.png) | Staging en us-west-2 con t3.medium y db.t3.medium. El plan de QA habilita SSH mediante la política de entrada. |
| [09 · Diagnóstico y corrección](evidencias/09_precondicion.png) | La precondición de producción rechaza t3.micro. El primer plan es inválido y su conteo parcial se descarta. Con t3.small se prevén 65 altas. |
| [10 · Balanceadores y destinos](evidencias/10_alb.png) | Ambos ALB están activos. El destino web y las dos réplicas Docker responden como healthy en el puerto 80. |
| [11 · Plan completo de dev desde cero](evidencias/11_plan_dev.png) | El plan local prevé 47 altas. La salida filtrada identifica los cinco parámetros SSM y el grupo de CloudWatch Logs que explican la diferencia con la base. |
| [12 · Inventario real de dev](evidencias/12_inventario.png) | El estado remoto de default contiene los seis objetos y suma 47 recursos administrados. El plan de verificación indica No changes. |
| [13 · Estado remoto y política de acceso](evidencias/13_estado.png) | DEV en us-east-1, IMDSv2 obligatorio, SSH habilitado y archivo terraform.tfstate en el prefijo de S3. |
| [14 · Prueba HTTP de ambos ALB](evidencias/14_http.png) | La página indica DEV y t3.micro. Seis consultas a la API reciben respuestas de las dos réplicas. |
| [15 · Parámetros y retención](evidencias/15_logs.png) | Terraform devuelve cinco nombres de parámetros. AWS confirma siete días de retención para el grupo de logs. |
| [16 · Conexión a MySQL](evidencias/16_mysql.png) | RDS figura disponible y cifrado. La consulta con TLS devuelve appdb, la versión del motor y la hora UTC. Solo acredita lectura. |
| [17 · Evaluación de expresiones](evidencias/17_console.png) | La consola evalúa el tipo t3.micro, dos subredes /24 y la condición de acceso SSH. El aviso de DynamoDB corresponde al segundo mecanismo de bloqueo. |
| [18 · Cambio externo y detección](evidencias/18_drift.png) | Se modifica solo la etiqueta Name del grupo web. El plan de actualización detecta también un atributo de RDS. El plan normal propone corregir un recurso. |
| [18b · Revisión del plan guardado](evidencias/18b_detalle.png) | El atributo de RDS es latest_restorable_time, administrado por AWS. Solo el grupo de seguridad requiere una actualización en el lugar. |
| [19 · Corrección y verificación en AWS](evidencias/19_correccion.png) | Se aplica un cambio sin altas ni bajas. AWS devuelve la etiqueta original y el siguiente plan confirma No changes. |
| [20 · Vista previa de cierre](evidencias/20_cierre.png) | El plan de desmantelamiento de dev propone 47 bajas. Se conserva el despliegue y se comprueba el inventario sin ejecutar la eliminación. |
