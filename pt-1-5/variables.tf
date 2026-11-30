###############################################################################
# Pt1.5 - Variables del desplegament
###############################################################################

variable "region" {
  description = "Regió AWS on es desplega la infraestructura"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nom del projecte, utilitzat per anomenar i etiquetar els recursos"
  type        = string
  default     = "pt1-5"
}

variable "instance_count" {
  description = "Nombre d'instàncies EC2 per cada subxarxa"
  type        = number
  default     = 2
}

variable "subnet_count" {
  description = "Nombre de subxarxes de cada tipus (públiques i privades)"
  type        = number
  default     = 2
}

variable "instance_type" {
  description = "Tipus d'instància EC2"
  type        = string
  default     = "t3.micro"
}

variable "instance_ami" {
  description = "AMI (imatge) d'Amazon Linux 2023 per a les instàncies"
  type        = string
  default     = "ami-0ba6f88277b01a779"
}

variable "create_s3_bucket" {
  description = "Crea el bucket S3 només si aquesta variable és true"
  type        = bool
  default     = true
}

variable "vpc_cidr" {
  description = "Rang CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "my_ip" {
  description = "Xarxa CIDR des de la qual es permet l'accés SSH (per defecte, totes)"
  type        = string
  default     = "0.0.0.0/0"
}
