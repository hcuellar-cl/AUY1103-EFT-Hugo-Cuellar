# Registro de evidencias · AUY1103

**Sesión del 15 de diciembre de 2026** · AWS Academy Learner Lab · región base `us-east-1` · estación de Hugo Cuellar.

Las capturas nativas de Ghostty conservan el color de Terraform, AWS CLI y jq. Se obtuvieron con `ghostty-mcp` y `screencapture` de macOS. La automatización envió comandos reales a zsh. El prompt identifica al usuario y al host de la sesión, y el título corresponde al directorio de trabajo. Cada PNG se conserva sin editar. La hora UTC corresponde a la modificación del archivo original al capturar la ventana. La tabla sigue el orden de estudio.

**Planes desde cero.** Las capturas 05, 07, 08, 09 y 11 usan una copia temporal de los módulos, plantillas, variables y archivo de bloqueo de dependencias. Se omitió `backend.tf` para usar estados locales vacíos en los workspaces dev, qa, staging y prod. Los planes consultaron AWS y quedaron sin aplicar. Las 41 y 47 altas son dos escenarios independientes.

**Laboratorio activo.** El workspace `default` del backend S3 ya administraba 47 recursos de dev. La captura 12 comprueba ese inventario. Las capturas 18 a 19 registran el cambio temporal de una etiqueta y su corrección con `terraform apply`. La captura 20 muestra únicamente la vista previa del cierre. La suite de la captura 02 usa proveedores simulados.

| Captura | Hora UTC | Método | Operador | Comando o herramienta | Qué demuestra |
|---|---|---|---|---|---|
| [01 · Validación de ambos módulos](01_validacion.png) | 2026-12-15 19:41:45 | ghostty-mcp | Claude Code | terraform version · fmt · validate | Terraform 1.17.3, formato recursivo y validación del módulo principal y del bootstrap. |
| [02 · Pruebas declarativas](02_pruebas.png) | 2026-12-15 19:42:25 | ghostty-mcp | Claude Code | terraform test | 15 casos aprobados y cero fallos con proveedores simulados. Los planes de esta suite no crean recursos en AWS. |
| [03 · Estado del bootstrap](03_backend.png) | 2026-12-15 19:42:57 | ghostty-mcp | Claude Code | terraform state list · aws s3api | Tres direcciones locales, versionado de S3 habilitado y cuatro controles de acceso público activos. |
| [04 · Cifrado y bloqueo](04_bloqueo.png) | 2026-12-15 19:44:15 | ghostty-mcp | Claude Code | terraform output · aws dynamodb · aws s3api | El backend usa la clave eft-plataforma/terraform.tfstate y el bloqueo nativo de S3. DynamoDB figura como ACTIVE y el cifrado predeterminado es AES256. |
| [05 · Plan base de dev desde cero](05_base.png) | 2026-12-15 19:54:55 | ghostty-mcp | Claude Code | terraform workspace new · terraform plan | Un workspace local vacío prevé 41 altas sin SSM ni CloudWatch Logs. No se aplicó este plan. |
| [06 · Salud de EC2](06_ec2.png) | 2026-12-15 19:43:18 | ghostty-mcp | Claude Code | aws ec2 | Una instancia web y dos nodos Docker t3.micro en dos zonas. Las comprobaciones de instancia y sistema figuran en estado ok. |
| [07 · Comparación de ambientes](07_ambientes.png) | 2026-12-15 19:59:12 | ghostty-mcp | Claude Code | TF_WORKSPACE · terraform plan | Con estados locales vacíos se prevén 49 altas en QA, 56 en staging y 65 en prod. Los tres planes quedaron sin aplicar. |
| [08 · Parámetros de tamaño, región y acceso](08_overrides.png) | 2026-12-15 20:01:20 | ghostty-mcp | Claude Code | terraform plan -var | Staging en us-west-2 con t3.medium y db.t3.medium. El plan de QA habilita SSH mediante la política de entrada. |
| [09 · Diagnóstico y corrección](09_precondicion.png) | 2026-12-15 20:03:28 | ghostty-mcp | Claude Code | terraform plan -var | La precondición de producción rechaza t3.micro. El primer plan es inválido y su conteo parcial se descarta. Con t3.small se prevén 65 altas. |
| [10 · Balanceadores y destinos](10_alb.png) | 2026-12-15 19:44:37 | ghostty-mcp | Claude Code | aws elbv2 | Ambos ALB están activos. El destino web y las dos réplicas Docker responden como healthy en el puerto 80. |
| [11 · Plan completo de dev desde cero](11_plan_dev.png) | 2026-12-15 19:56:09 | ghostty-mcp | Claude Code | terraform workspace show · terraform plan | El plan local prevé 47 altas. La salida filtrada identifica los cinco parámetros SSM y el grupo de CloudWatch Logs que explican la diferencia con la base. |
| [12 · Inventario real de dev](12_inventario.png) | 2026-12-15 19:46:07 | ghostty-mcp | Claude Code | terraform workspace show · state list · plan | El estado remoto de default contiene los seis objetos y suma 47 recursos administrados. El plan de verificación indica No changes. |
| [13 · Estado remoto y política de acceso](13_estado.png) | 2026-12-15 19:46:34 | ghostty-mcp | Claude Code | terraform output · aws s3 | DEV en us-east-1, IMDSv2 obligatorio, SSH habilitado y archivo terraform.tfstate en el prefijo de S3. |
| [14 · Prueba HTTP de ambos ALB](14_http.png) | 2026-12-15 19:46:59 | ghostty-mcp | Claude Code | terraform output · curl | La página indica DEV y t3.micro. Seis consultas a la API reciben respuestas de las dos réplicas. |
| [15 · Parámetros y retención](15_logs.png) | 2026-12-15 19:47:19 | ghostty-mcp | Claude Code | terraform output · aws logs | Terraform devuelve cinco nombres de parámetros. AWS confirma siete días de retención para el grupo de logs. |
| [16 · Conexión a MySQL](16_mysql.png) | 2026-12-15 19:43:49 | ghostty-mcp | Claude Code | aws rds · terraform output · mycli | RDS figura disponible y cifrado. La consulta con TLS devuelve appdb, la versión del motor y la hora UTC. Solo acredita lectura. |
| [17 · Evaluación de expresiones](17_console.png) | 2026-12-15 19:47:37 | ghostty-mcp | Claude Code | terraform console | La consola evalúa el tipo t3.micro, dos subredes /24 y la condición de acceso SSH. El aviso de DynamoDB corresponde al segundo mecanismo de bloqueo. |
| [18 · Cambio externo y detección](18_drift.png) | 2026-12-15 19:50:05 | ghostty-mcp | Claude Code | terraform output · aws ec2 · terraform plan | Se modifica solo la etiqueta Name del grupo web. El plan de actualización detecta también un atributo de RDS. El plan normal propone corregir un recurso. |
| [18b · Revisión del plan guardado](18b_detalle.png) | 2026-12-15 19:50:24 | ghostty-mcp | Claude Code | terraform show | El atributo de RDS es latest_restorable_time, administrado por AWS. Solo el grupo de seguridad requiere una actualización en el lugar. |
| [19 · Corrección y verificación en AWS](19_correccion.png) | 2026-12-15 19:52:09 | ghostty-mcp | Claude Code | terraform apply · aws ec2 · terraform plan | Se aplica un cambio sin altas ni bajas. AWS devuelve la etiqueta original y el siguiente plan confirma No changes. |
| [20 · Vista previa de cierre](20_cierre.png) | 2026-12-15 19:53:35 | ghostty-mcp | Claude Code | terraform plan -destroy · terraform state list | El plan de desmantelamiento de dev propone 47 bajas. Se conserva el despliegue y se comprueba el inventario sin ejecutar la eliminación. |

## Integridad de los archivos

Desde la raíz del repositorio, verificar los PNG en macOS.

```bash
(cd evidencias && shasum -a 256 -c SHA256SUMS)
```
