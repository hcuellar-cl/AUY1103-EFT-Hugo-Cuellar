# Plataforma Multi-Ambiente Parametrizada en AWS con Terraform

## 1. Arquitectura de la Solución

Este proyecto implementa de forma declarativa una arquitectura de tres capas en Amazon Web Services (AWS), adaptada y verificada en **AWS Academy Learner Lab**, capaz de desplegarse en múltiples ambientes (`dev`, `qa` y `prod`) a partir de una única base de código HCL. Los parámetros propios de cada entorno y de la red se suministran mediante variables de entrada, mientras que la nomenclatura, el etiquetado, el escalamiento horizontal de servidores, la alta disponibilidad, las reglas de seguridad administrativas y las políticas de persistencia de datos se derivan dinámicamente mediante **funciones built-in** y **expresiones condicionales**.

```mermaid
flowchart TD
    Internet(["Internet"])
    
    subgraph VPC["VPC (var.vpc_cidr) · Zonas: slice(azs, 0, var.cantidad_zonas)"]
        direction TB
        
        subgraph PublicSubnets["Subredes Públicas — cidrsubnet(var.vpc_cidr, 8, idx + 1)"]
            ALB_Web["ALB Sitio Estático<br/>substr(prefijo-web, 0, 32)"]
            ALB_Api["ALB Backends<br/>substr(prefijo-api, 0, 32)"]
            EC2_Web["EC2 Sitio Estático<br/>Apache2 · Ambiente en upper()"]
            EC2_Back1["EC2 Backend 1..N (Docker)<br/>N = lookup(config, ambiente)"]
            NAT["NAT Gateway (Opcional)<br/>Habilitado solo si local.es_prod"]
        end

        subgraph DataSubnets["Subredes de Datos (var.crear_subred_datos) — cidrsubnet(var.vpc_cidr, 8, idx + 11)"]
            RDS[("RDS MySQL 8.0<br/>multi_az = local.es_prod<br/>deletion_protection = local.es_prod")]
        end
    end

    Snapshot[["Snapshot Final RDS<br/>Restaurable con var.snapshot_restauracion"]]

    Internet --> ALB_Web
    Internet --> ALB_Api
    ALB_Web --> EC2_Web
    ALB_Api --> EC2_Back1
    EC2_Back1 --> RDS
    RDS -. "terraform destroy" .-> Snapshot
```

### Componentes Principales de la Arquitectura

1. **Red Perimetral y Subredes Dinámicas (`terraform-aws-modules/vpc/aws ~> 5.0`):**
   - Selecciona dinámicamente entre 2 y 3 zonas de disponibilidad con `slice()` y `sort()` sobre `data.aws_availability_zones.available.names` (excluyendo `us-east-1e` para garantizar compatibilidad con instancias `t3.micro` y `t3.small`).
   - Calcula los bloques CIDR de las subredes públicas, privadas y de datos mediante expresiones `for`, `range()` y la función `cidrsubnet()`.
   - Aprovisiona un único **NAT Gateway** exclusivamente cuando `local.es_prod` es `true`, optimizando el consumo de recursos en `dev` y `qa`.
2. **Rama Sitio Web Estático (`${prefijo}-web`):**
   - Compuesta por un Application Load Balancer público (`aws_lb.static_alb`), un Target Group HTTP:80 y una instancia EC2 aprovisionada mediante el módulo local `./modules/servidor` (con llave SSH `vockey` compatible con `labuser.pem`).
   - El script de arranque se genera con `templatefile()` a partir de `templates/static_web.sh.tftpl`, exhibiendo el ambiente activo en mayúsculas (`upper()`) y los integrantes formateados con `title()` y `join()`.
3. **Rama Backends Docker (`${prefijo}-api`):**
   - Compuesta por un segundo Application Load Balancer (`aws_lb.backend_alb`), un Target Group con política Round Robin y `N` instancias EC2 creadas iterativamente con `count = local.cantidad_backends` (`2` en `dev`, `3` en `qa`, `4` en `prod`).
   - Cada nodo ejecuta un contenedor Docker Nginx renderizado con `templatefile()` desde `templates/backend_docker.sh.tftpl` que reporta el hostname del contenedor y el número de réplica.
4. **Capa de Persistencia Relacional (`RDS MySQL 8.0`):**
   - Instancia `aws_db_instance.mysql` habilitada condicionalmente mediante `count = var.crear_subred_datos ? 1 : 0`.
   - Utiliza `random_password` para la credencial maestra y `random_id` para garantizar la unicidad del identificador del snapshot final en cada ciclo de vida.

---

## 2. Convención de Nombres y Etiquetado Estándar

### 2.1 Construcción del Prefijo Único

En `locals.tf`, todas las entradas de texto se limpian con `trimspace()`, se convierten a minúsculas con `lower()`, se reemplazan espacios internos por guiones con `replace()` y se concatenan con `format()`:

```hcl
empresa_normalizada  = lower(replace(trimspace(var.empresa), " ", "-"))
proyecto_normalizado = lower(replace(trimspace(var.proyecto), " ", "-"))
ambiente_normalizado = lower(trimspace(var.environment))

prefijo = lower(format("%s-%s-%s", local.empresa_normalizada, local.proyecto_normalizado, local.ambiente_normalizado))
```

Para respetar el límite estricto de **32 caracteres** impuesto por AWS en los nombres de Application Load Balancers y Target Groups, se aplica la función `substr()`:

| Recurso | Expresión en `locals.tf` | Resultado en `dev` | Longitud |
|---|---|---|---|
| ALB Sitio Estático | `substr(format("%s-web", local.prefijo), 0, 32)` | `empresa-proyecto-dev-web` | 24 caracteres |
| ALB Backends Docker | `substr(format("%s-api", local.prefijo), 0, 32)` | `empresa-proyecto-dev-api` | 24 caracteres |
| Target Group Web | `substr(format("%s-web-tg", local.prefijo), 0, 32)` | `empresa-proyecto-dev-web-tg` | 27 caracteres |
| Target Group API | `substr(format("%s-api-tg", local.prefijo), 0, 32)` | `empresa-proyecto-dev-api-tg` | 27 caracteres |

### 2.2 Etiquetas Transversales (`tags_comunes`)

Las etiquetas corporativas se construyen en `locals.tf` combinando mapas mediante `merge()`, aplicando `upper()` al ambiente y `distinct()`, `title()` y `join(" - ", ...)` a la lista de integrantes (usando el separador `" - "` para cumplir con la expresión regular de valores de etiquetas en AWS ELBv2 y RDS). Se propagan automáticamente a todos los recursos mediante `default_tags` en el proveedor AWS y mediante `merge(local.tags_comunes, { Name = ... })` en cada bloque de recurso.

---

## 3. Tabla de Funciones Built-in Utilizadas

A continuación se documentan todas las funciones predefinidas empleadas en el proyecto, indicando su categoría, el archivo exacto, la línea donde se invocan y su propósito técnico:

| Categoría | Función | Archivo y Línea(s) | Propósito en el Proyecto |
|---|---|---|---|
| **Cadenas** | `lower()` | `locals.tf` (L7, L8, L9, L12, L23) | Convierte a minúsculas los nombres de empresa, proyecto, ambiente, prefijo global e integrantes. |
| **Cadenas** | `upper()` | `locals.tf` (L30)<br/>`main.tf` (L354, L437)<br/>`outputs.tf` (L14) | Transforma `var.environment` a mayúsculas (`DEV`, `QA`, `PROD`) para etiquetas, plantillas web y salidas. |
| **Cadenas** | `title()` | `locals.tf` (L23)<br/>`main.tf` (L357) | Formatea en *Title Case* cada nombre de la lista de integrantes y el título del proyecto en el sitio estático. |
| **Cadenas** | `format()` | `locals.tf` (L12, L15–L18)<br/>`main.tf` (L428)<br/>`outputs.tf` (L12, L26, L57, L68, L74, L80) | Ensambla el prefijo global (`%s-%s-%s`), nombres de instancias con ceros (`%s-backend-%02d`) y textos de salida. |
| **Cadenas** | `replace()` | `locals.tf` (L7, L8) | Sustituye espacios en blanco por guiones (`" "` → `"-"`) en `var.empresa` y `var.proyecto`. |
| **Cadenas** | `trimspace()` | `variables.tf` (L31, L43)<br/>`locals.tf` (L7–L9, L23, L104, L105, L108) | Elimina espacios laterales y saltos de línea finales (como el retorno de carro de `checkip.amazonaws.com`). |
| **Cadenas** | `substr()` | `locals.tf` (L15, L16, L17, L18) | Acota los nombres de los dos ALB y sus Target Groups a un máximo de 32 caracteres. |
| **Cadenas** | `join()` | `locals.tf` (L25) | Une los nombres de los integrantes formateados con `" - "` en una sola cadena para la etiqueta `Owner`. |
| **Colecciones** | `merge()` | `locals.tf` (L28)<br/>`main.tf` (L99, L142, L170, L210, L250, L285, L302, L326, L384, L408, L505)<br/>`modules/servidor/main.tf` (L15) | Fusiona los mapas de etiquetas comunes con la etiqueta específica `Name` de cada recurso. |
| **Colecciones** | `lookup()` | `locals.tf` (L63–L67)<br/>`main.tf` (L126, L154, L194, L234) | Obtiene del mapa `local.config` los valores del ambiente con valor por defecto de respaldo. |
| **Colecciones** | `slice()` | `locals.tf` (L70) | Extrae las primeras `var.cantidad_zonas` zonas de disponibilidad de la región. |
| **Colecciones** | `sort()` | `locals.tf` (L70) | Ordena alfabéticamente la lista de zonas de disponibilidad antes de recortarla con `slice()`. |
| **Colecciones** | `contains()` | `variables.tf` (L8, L19)<br/>`locals.tf` (L134)<br/>`main.tf` (L191, L231) | Valida regiones y ambientes permitidos, y filtra reglas de seguridad en bloques `dynamic` con `for ... if`. |
| **Colecciones** | `length()` | `variables.tf` (L54)<br/>`main.tf` (L64, L431)<br/>`modules/servidor/main.tf` (L24) | Valida listas no vacías, comprueba zonas disponibles y distribuye instancias en subredes con módulo (`%`). |
| **Colecciones** | `distinct()` | `locals.tf` (L23) | Elimina elementos duplicados en `var.integrantes` antes de transformar los nombres. |
| **Colecciones** | `zipmap()` | `locals.tf` (L88) | Crea un mapa clave-valor asociando cada zona de disponibilidad con su CIDR de subred pública. |
| **Colecciones** | `keys()` | `locals.tf` (L89) | Obtiene la lista de claves de ambientes definidos en `local.config`. |
| **Colecciones** | `values()` | `locals.tf` (L90) | Extrae la lista de objetos de configuración de `local.config`. |
| **Colecciones** | `index()` | `main.tf` (L109) | Localiza el índice numérico de una zona en `local.zonas` dentro del recurso iterado con `for_each`. |
| **Colecciones** | `range()` | `locals.tf` (L74, L79, L84) | Genera la secuencia de índices numéricos según `var.cantidad_zonas` para calcular subredes con `cidrsubnet()`. |
| **Colecciones** | `coalesce()` | `locals.tf` (L104) | Evalúa de forma segura `var.snapshot_restauracion` cuando su valor es `null`. |
| **Colecciones** | `try()` | `outputs.tf` (L26, L68, L74, L80) | Previene errores de índice al consultar outputs de recursos opcionales (`count = 0`). |
| **Red** | `cidrsubnet()` | `locals.tf` (L74, L79, L84) | Calcula dinámicamente los rangos `/24` de subredes públicas, privadas y de datos desde `var.vpc_cidr`. |
| **Red** | `cidrhost()` | `variables.tf` (L66)<br/>`locals.tf` (L91) | Valida que `var.vpc_cidr` sea un bloque CIDR válido y calcula la IP del gateway de la red. |
| **Red** | `cidrnetmask()` | `locals.tf` (L92) | Obtiene la máscara decimal punteada correspondiente al bloque CIDR de la VPC. |
| **Codificación** | `templatefile()` | `main.tf` (L353, L436) | Renderiza los scripts `static_web.sh.tftpl` y `backend_docker.sh.tftpl` parametrizados por ambiente. |
| **Validación** | `can()` | `variables.tf` (L31, L43, L66) | Evalúa sin interrupción si `regex()` y `cidrhost()` se ejecutan sin error dentro de bloques `validation`. |
| **Validación** | `regex()` | `variables.tf` (L31, L43, L66) | Verifica el patrón alfanumérico de `empresa` y `proyecto`, y el prefijo `/16`–`/20` de `vpc_cidr`. |

---

## 4. Matriz de Condiciones y Parametrización por Ambiente

Todos los parámetros operativos se derivan en `locals.tf` y `main.tf` a partir de `var.environment`, `var.cantidad_zonas`, `var.crear_subred_datos` y `var.conservar_datos`:

| Parámetro | `dev` | `qa` | `prod` | Implementación en Código HCL |
|---|---|---|---|---|
| **Backends Docker** | `2` | `3` | `4` | `lookup(local.config_ambiente, "backends", 2)` |
| **Tipo de instancia EC2** | `t3.micro` | `t3.micro` | `t3.small` | `lookup(local.config_ambiente, "instance_type", "t3.micro")` |
| **Clase RDS MySQL** | `db.t3.micro` | `db.t3.micro` | `db.t3.small` | `lookup(local.config_ambiente, "db_class", "db.t3.micro")` |
| **Zonas de disponibilidad** | `2` | `2` | `3` | `slice(sort(data.aws_availability_zones.available.names), 0, var.cantidad_zonas)` |
| **Subredes públicas** | `2` (`/24`) | `2` (`/24`) | `3` (`/24`) | `[for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 8, idx + 1)]` |
| **Subredes de datos** | `2` (`/24`) | `2` (`/24`) | `3` (`/24`) | `var.crear_subred_datos ? [for idx in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 8, idx + 11)] : []` |
| **NAT Gateway** | No (`false`) | No (`false`) | Sí, 1 (`true`) | `enable_nat_gateway = local.es_prod` y `single_nat_gateway = local.es_prod` |
| **RDS Multi-AZ** | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **Retención backups RDS** | `1` día | `3` días | `7` días | `lookup(local.config_ambiente, "backup_retention", 1)` |
| **Snapshot final RDS** | Según `var.conservar_datos` | Sí (`skip = false`) | Sí (`skip = false`) | `skip_final_snapshot = !(local.es_prod \|\| var.environment == "qa" \|\| var.conservar_datos)` |
| **`deletion_protection` RDS** | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **Regla SSH (puerto 22)** | Sí (IP operador) | No | No | `dynamic "ingress"` con `[for r in local.reglas_seguridad : r if contains(r.ambientes, var.environment)]` |
| **Etiqueta `Environment`** | `DEV` | `QA` | `PROD` | `upper(var.environment)` |
| **Prefijo de nombres** | `empresa-proyecto-dev` | `empresa-proyecto-qa` | `empresa-proyecto-prod` | `lower(format("%s-%s-%s", local.empresa_normalizada, local.proyecto_normalizado, local.ambiente_normalizado))` |

### Comparativa de Recursos Planificados por Ambiente

| Categoría / Recurso | `dev` (`dev.tfvars`) | `qa` (`qa.tfvars`) | `prod` (`prod.tfvars`) |
|---|---|---|---|
| **Subredes Públicas** | 2 (`10.0.1.0/24`, `10.0.2.0/24`) | 2 (`10.1.1.0/24`, `10.1.2.0/24`) | 3 (`10.2.1.0/24` .. `10.2.3.0/24`) |
| **Subredes de Datos** | 2 (`10.0.11.0/24`, `10.0.12.0/24`) | 2 (`10.1.11.0/24`, `10.1.12.0/24`) | 3 (`10.2.11.0/24` .. `10.2.13.0/24`) |
| **Subredes Privadas + NAT GW** | 0 subredes / 0 NAT GW | 0 subredes / 0 NAT GW | 3 subredes + 1 EIP + 1 NAT Gateway |
| **Servidor Sitio Estático** | 1 × `t3.micro` | 1 × `t3.micro` | 1 × `t3.small` |
| **Backends Docker (`count`)** | 2 × `t3.micro` | 3 × `t3.micro` | 4 × `t3.small` |
| **Regla SSH 22 en SGs EC2** | Presente (2 SGs con puerto 22) | Omitida por filtro `for ... if` | Omitida por filtro `for ... if` |
| **RDS MySQL 8.0** | `db.t3.micro` (Single-AZ, retención 1d) | `db.t3.micro` (Single-AZ, retención 3d) | `db.t3.small` (Multi-AZ, retención 7d, protegido) |
| **Total de recursos en el Plan** | **41 recursos** | **43 recursos** | **60 recursos** |

---

## 5. Justificación Técnica: Limitación de `lifecycle { prevent_destroy }` y Alternativa Condicional

### 5.1 ¿Por qué `lifecycle { prevent_destroy }` no admite variables ni expresiones?

En Terraform, el bloque `lifecycle` (`prevent_destroy`, `create_before_destroy`, `ignore_changes`) contiene **meta-argumentos evaluados de manera estática durante la fase inicial de análisis sintáctico (parsing) del código HCL**, antes de que Terraform evalúe variables de entrada, valores `locals` o construya el grafo de dependencias (DAG).

Si se intenta escribir `prevent_destroy = local.es_prod` o `prevent_destroy = var.proteger_bd`, el motor de Terraform aborta de inmediato en `terraform validate` con el error:

```text
Error: Variables not allowed
Variables may not be used here.
```

Esta restricción es intencional en el diseño del lenguaje: Terraform exige que las guardas de ciclo de vida sean literales booleanos constantes (`true` o `false`) para garantizar que la protección de un recurso sea determinista incluso si el estado o las variables están incompletos. Sin embargo, fijar `prevent_destroy = true` de manera literal impediría ejecutar `terraform destroy` en el ambiente `dev` dentro del laboratorio.

### 5.2 Cómo se reemplazó esa protección en `prod`

Para proteger la base de datos únicamente en producción sin bloquear la limpieza del ambiente de desarrollo, se delegó la salvaguarda al atributo nativo del recurso `aws_db_instance`:

```hcl
deletion_protection = local.es_prod ? true : false
```

- **En `prod` (`local.es_prod == true`):** El atributo `deletion_protection` se envía como `true` a la API de AWS RDS. Si alguien intenta destruir la instancia con `terraform destroy` o desde la consola/CLI de AWS, el propio servicio RDS rechaza la operación con el error `InvalidParameterCombination: Cannot delete protected DB Instance`, protegiendo los datos críticos.
- **En `dev` y `qa` (`local.es_prod == false`):** El atributo toma el valor `false`, permitiendo destruir la infraestructura al finalizar la sesión de laboratorio y resguardar el presupuesto disponible.

---

## 6. Análisis de Impacto por Cambio de Parámetros de Red en la VPC

Al modificar en el ambiente `dev` los parámetros de red (`var.cantidad_zonas` de `2` a `3`, o `var.vpc_cidr` de `"10.0.0.0/16"` a `"10.20.0.0/16"`) y ejecutar `terraform plan`, Terraform distingue entre dos tipos de acciones:

### Escenario A: Cambio de `var.cantidad_zonas` (de `2` a `3` zonas en `dev` → `Plan: 5 to add, 3 to change, 0 to destroy`)

1. **Recursos que se crean (`+ create`, 5 recursos):**
   - `module.vpc.aws_subnet.public[2]` (`10.0.3.0/24` en `us-east-1c`) y su `aws_route_table_association.public[2]`.
   - `module.vpc.aws_subnet.database[2]` (`10.0.13.0/24` en `us-east-1c`) y su `aws_route_table_association.database[2]`.
   - `terraform_data.identidad_zona_publica["us-east-1c"]`.
2. **Recursos que se modifican en sitio (`~ update in-place`, 3 recursos):**
   - `aws_lb.static_alb` y `aws_lb.backend_alb`: Los Application Load Balancers actualizan su atributo `subnets` en caliente (`~`) para adjuntar la tercera subred pública sin interrumpir el servicio.
   - `module.vpc.aws_db_subnet_group.database[0]`: Actualiza `subnet_ids` en sitio (`~`) agregando la tercera subred de datos.
3. **Recursos que se destruyen o recrean (`-/+`):**
   - **0 recursos (`0 to destroy`).** Las instancias EC2 existentes en los índices `[0]` (`us-east-1a`) y `[1]` (`us-east-1b`) conservan su `subnet_id` original y **no se recrean**.

### Escenario B: Cambio de `var.vpc_cidr` (de `"10.0.0.0/16"` a `"10.20.0.0/16"`)

1. **Recursos que se recrean (`-/+ destroy and then create replacement`):**
   - `module.vpc.aws_vpc.this[0]`: En la API de AWS EC2, el bloque CIDR primario (`cidr_block`) de una VPC es un atributo **inmutable**. Cambiarlo fuerza el reemplazo (`# forces replacement`) de la VPC completa.
   - `module.vpc.aws_subnet.public[*]` y `module.vpc.aws_subnet.database[*]`: Al derivarse con `cidrsubnet(var.vpc_cidr, ...)`, sus bloques cambian a `10.20.x.0/24`. El CIDR de una subred es inmutable en AWS, por lo que todas las subredes se destruyen y recrean (`-/+`).
   - `module.servidor_estatico.aws_instance.this` y `module.backends[*].aws_instance.this`: Como las subredes donde residen sus interfaces de red (`subnet_id`) se reemplazan por nuevos IDs, todas las instancias EC2 deben ser destruidas y recreadas (`-/+`).
   - `aws_security_group.*`, `aws_lb.*`, `aws_lb_target_group.*` y `aws_db_instance.mysql[0]`: Al estar atados al atributo inmutable `vpc_id` (o grupo de subredes de la VPC reemplazada), toda la jerarquía dependiente experimenta recreación (`-/+`).

---

## 7. Documentación del Módulo Local `./modules/servidor`

El módulo local encapsula el aprovisionamiento estandarizado de instancias EC2 en subredes de VPC, aplicando `vpc_security_group_ids`, `key_name = "vockey"` (para acceso SSH con `labuser.pem` en el Learner Lab), reemplazo automático ante cambios de `user_data` y una precondición de seguridad.

### 7.1 Justificación de Iteración: `count` vs `for_each`

- Se emplea **`count = local.cantidad_backends`** al invocar `module "backends"` porque los servidores backend Docker son réplicas de cómputo idénticas e intercambiables (*stateless*), cuya cantidad escala numéricamente según el ambiente (`2`, `3` o `4`).
- Se emplea **`for_each = local.mapa_zonas_subredes`** en `terraform_data.identidad_zona_publica` y en los bloques `dynamic "ingress"` porque cada elemento posee una identidad propia basada en clave (el nombre de la zona de disponibilidad o la regla de red), evitando desplazamientos de índice.

### 7.2 Interfaz de Entrada (`modules/servidor/variables.tf`)

| Variable | Tipo | Obligatoria | Default | Descripción |
|---|---|---|---|---|
| `nombre` | `string` | Sí | — | Nombre identificador asignado a la instancia EC2 en la etiqueta `Name`. |
| `ami_id` | `string` | Sí | — | Identificador de la imagen AMI utilizada para crear la instancia. |
| `instance_type` | `string` | No | `"t3.micro"` | Tipo y capacidad de cómputo de la instancia EC2. |
| `subnet_id` | `string` | Sí | — | Identificador de la subred VPC donde se aloja la instancia. |
| `security_group_ids` | `list(string)` | Sí | — | Lista de IDs de Security Groups asociados mediante `vpc_security_group_ids`. |
| `associate_public_ip` | `bool` | No | `true` | Define si la instancia recibe una dirección IPv4 pública al iniciarse. |
| `key_name` | `string` | No | `"vockey"` | Par de llaves SSH asignado a la instancia (`vockey` / `labuser.pem` en Learner Lab). |
| `user_data` | `string` | No | `null` | Script de inicialización renderizado con `templatefile()`. |
| `tags` | `map(string)` | No | `{}` | Mapa de etiquetas comunes heredadas desde el módulo raíz. |

### 7.3 Interfaz de Salida (`modules/servidor/outputs.tf`)

| Output | Tipo | Descripción |
|---|---|---|
| `instance_id` | `string` | Identificador único de la instancia EC2 creada (`i-...`). |
| `private_ip` | `string` | Dirección IPv4 privada asignada a la interfaz de red en la VPC. |
| `public_ip` | `string` | Dirección IPv4 pública asignada a la instancia EC2. |
