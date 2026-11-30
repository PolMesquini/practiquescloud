###############################################################################
# Pt1.5 - Provider AWS
#
# Configura el proveïdor oficial d'AWS i fixa la regió de treball a partir de
# la variable "region". Els "default_tags" s'apliquen automàticament a tots els
# recursos que suporten etiquetes.
###############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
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
