###############################################################################
# Pt1.6 - Variables del desplegament
###############################################################################

variable "region" {
  description = "Regió AWS on es desplega la infraestructura"
  type        = string
  default     = "us-west-2"
}

variable "project_name" {
  description = "Nom del projecte, utilitzat per anomenar i etiquetar els recursos"
  type        = string
  default     = "pt1-6"
}

variable "private_instance_count" {
  description = "Nombre d'instàncies EC2 privades (i de subxarxes privades) a desplegar"
  type        = number
  default     = 2
}

variable "instance_type" {
  description = "Tipus d'instància EC2"
  type        = string
  default     = "t3.micro"
}

variable "instance_ami" {
  description = "AMI (imatge) d'Amazon Linux 2023 per a les instàncies (us-west-2)"
  type        = string
  default     = "ami-06c835a3034dd8168"
}

variable "vpc_cidr" {
  description = "Rang CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "allowed_ip" {
  description = "Adreça IP/CIDR des de la qual es permet l'accés SSH al Bastion Host"
  type        = string
  default     = "81.42.248.211/32"
}
