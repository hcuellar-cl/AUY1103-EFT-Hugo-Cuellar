# Configuración del proveedor AWS con región parametrizada y etiquetas transversales automáticas
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.tags_comunes
  }
}
