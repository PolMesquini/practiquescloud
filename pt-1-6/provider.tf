###############################################################################
# Pt1.6 - Provider i versions requerides
#
# Configura els proveïdors oficials d'AWS, TLS (per generar claus SSH) i Local
# (per desar les claus i la configuració SSH en local). La regió es fixa a
# partir de la variable "region" i s'apliquen etiquetes per defecte a tots els
# recursos que ho suporten.
###############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

# Proveïdor AWS: la regió prové de la variable "region".
provider "aws" {
  region = var.region

  # Etiquetes aplicades per defecte a tots els recursos.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
    }
  }
}
