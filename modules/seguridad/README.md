# Módulo Local `./modules/seguridad`

Encapsula la creación estandarizada de grupos de seguridad (`aws_security_group`) mediante reglas declarativas `dynamic "ingress"` y `dynamic "egress"`, eliminando la duplicación de código entre capas de balanceo (`edge`), cómputo (`compute`) y datos (`data`).

## Características

- Soporte simultáneo de reglas basadas en `cidr_blocks` y referencias encadenadas entre `security_groups`.
- `lifecycle { create_before_destroy = true }` para evitar interrupciones al reemplazar grupos de seguridad referenciados por instancias o balanceadores.
- Validaciones estrictas de puertos (`-1..65535`), protocolos (`tcp`, `udp`, `icmp`, `-1`) y precondiciones que impiden reglas huérfanas sin origen o destino.

## Entradas Principales

| Variable | Tipo | Obligatoria | Default | Descripción |
|---|---|---|---|---|
| `name` | `string` | Sí | — | Nombre del Security Group. |
| `description` | `string` | Sí | — | Descripción funcional del grupo. |
| `vpc_id` | `string` | Sí | — | ID de la VPC objetivo. |
| `tier` | `string` | No | `"compute"` | Capa arquitectónica (`edge`, `compute`, `data`). |
| `ingress_rules` | `list(object)` | No | `[]` | Lista tipada de reglas entrantes. |
| `egress_rules` | `list(object)` | No | Salida `0.0.0.0/0` | Lista tipada de reglas salientes. |
| `tags` | `map(string)` | No | `{}` | Etiquetas transversales heredadas. |

## Salidas

| Output | Descripción |
|---|---|
| `security_group_id` | ID del Security Group (`sg-...`). |
| `security_group_arn` | ARN del Security Group. |
| `security_group_name` | Nombre asignado al Security Group. |
