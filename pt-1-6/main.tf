###############################################################################
# Pt1.6 - Arquitectura de xarxa segura a AWS amb Terraform
#
# Desplega:
#   - 1 VPC (10.0.0.0/16) amb 1 subxarxa pública (10.0.1.0/24) i Internet Gateway.
#   - N subxarxes privades (cidrsubnet a partir de 10.0.2.0/24) rotades entre AZs.
#   - 1 NAT Gateway (amb EIP pròpia) per a l'accés sortint de les privades.
#   - 1 Bastion Host (EC2 públic amb EIP) + N instàncies EC2 privades.
#   - Security Groups (bastió i privades) amb accés SSH restringit.
#   - 1 + N parells de claus SSH (tls_private_key + aws_key_pair) desades en local.
#   - 1 bucket S3 privat amb còpia de seguretat de totes les claus públiques.
#   - Configuració SSH dinàmica (ssh_config_per_connectar.txt) via templatefile().
###############################################################################

# ---------------------------------------------------------------------------
# Dades del compte i de les Zones de Disponibilitat
# ---------------------------------------------------------------------------
data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# VPC
# ---------------------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

# ---------------------------------------------------------------------------
# Internet Gateway (IGW) associat a la VPC
# ---------------------------------------------------------------------------
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

# ---------------------------------------------------------------------------
# Subxarxa pública (per al Bastion Host)
# ---------------------------------------------------------------------------
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 1) # 10.0.1.0/24
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public-subnet"
  }
}

# ---------------------------------------------------------------------------
# N subxarxes privades, amb CIDR dinàmic i rotació entre AZs
# ---------------------------------------------------------------------------
resource "aws_subnet" "private" {
  count = var.private_instance_count

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 2) # 10.0.2.0/24, 10.0.3.0/24, ...
  availability_zone = data.aws_availability_zones.available.names[count.index % length(data.aws_availability_zones.available.names)]

  tags = {
    Name = "${var.project_name}-private-subnet-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Taula de rutes pública: 0.0.0.0/0 -> Internet Gateway
# ---------------------------------------------------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# ---------------------------------------------------------------------------
# NAT Gateway (amb EIP pròpia) a la subxarxa pública
# ---------------------------------------------------------------------------
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-nat-eip"
  }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  depends_on    = [aws_internet_gateway.main]

  tags = {
    Name = "${var.project_name}-nat"
  }
}

# ---------------------------------------------------------------------------
# Taula de rutes privada: 0.0.0.0/0 -> NAT Gateway (associada a totes les privades)
# ---------------------------------------------------------------------------
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-private-rt"
  }
}

resource "aws_route_table_association" "private" {
  count          = var.private_instance_count
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# ---------------------------------------------------------------------------
# Security Groups
# ---------------------------------------------------------------------------
# Bastion SG: SSH (22) entrant només des de var.allowed_ip i sortida SSH cap a
# les subxarxes privades.
resource "aws_security_group" "bastion" {
  name        = "${var.project_name}-bastion-sg"
  description = "Bastion Host: SSH entrant restringit i sortida SSH cap a les privades"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH des de la IP permesa"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ip]
  }

  egress {
    description = "SSH cap a les instancies privades"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [for s in aws_subnet.private : s.cidr_block]
  }

  tags = {
    Name = "${var.project_name}-bastion-sg"
  }
}

# Private SG: SSH (22) només des del Security Group del bastió i des de si
# mateix (self = true). Sortida total per accedir a Internet a través del NAT.
resource "aws_security_group" "private" {
  name        = "${var.project_name}-private-sg"
  description = "Instancies privades: SSH nomes des del bastio i entre elles"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "SSH des del bastio"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  ingress {
    description = "SSH entre instancies privades"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    self        = true
  }

  egress {
    description = "Sortida a Internet a traves del NAT Gateway"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-private-sg"
  }
}

# ---------------------------------------------------------------------------
# Generació dinàmica de claus SSH (1 per al bastió + N per a les privades)
# ---------------------------------------------------------------------------
resource "tls_private_key" "bastion" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "tls_private_key" "private" {
  count     = var.private_instance_count
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "bastion" {
  key_name   = "${var.project_name}-bastion"
  public_key = tls_private_key.bastion.public_key_openssh
}

resource "aws_key_pair" "private" {
  count      = var.private_instance_count
  key_name   = "${var.project_name}-private-${count.index + 1}"
  public_key = tls_private_key.private[count.index].public_key_openssh
}

# Claus privades desades en local amb permisos 0400.
resource "local_file" "bastion_key" {
  content         = tls_private_key.bastion.private_key_pem
  filename        = "${path.module}/bastion.pem"
  file_permission = "0400"
}

resource "local_file" "private_key" {
  count           = var.private_instance_count
  content         = tls_private_key.private[count.index].private_key_pem
  filename        = "${path.module}/private-${count.index + 1}.pem"
  file_permission = "0400"
}

# ---------------------------------------------------------------------------
# Instància EC2: Bastion Host a la subxarxa pública amb IP Elàstica (EIP) fixa
# ---------------------------------------------------------------------------
resource "aws_instance" "bastion" {
  ami                         = var.instance_ami
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  key_name                    = aws_key_pair.bastion.key_name
  vpc_security_group_ids      = [aws_security_group.bastion.id]
  associate_public_ip_address = true

  tags = {
    Name = "${var.project_name}-bastion"
  }
}

resource "aws_eip" "bastion" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-bastion-eip"
  }
}

resource "aws_eip_association" "bastion" {
  instance_id   = aws_instance.bastion.id
  allocation_id = aws_eip.bastion.id
}

# ---------------------------------------------------------------------------
# N instàncies EC2 privades, cadascuna a la seva subxarxa privada, sense IP
# pública i amb la seva clau SSH individual.
# ---------------------------------------------------------------------------
resource "aws_instance" "private" {
  count = var.private_instance_count

  ami                         = var.instance_ami
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private[count.index].id
  key_name                    = aws_key_pair.private[count.index].key_name
  vpc_security_group_ids      = [aws_security_group.private.id]
  associate_public_ip_address = false

  # NOTA D'ENTORN: en aquest laboratori (AWS Academy / voclabs) un procés
  # automàtic acaba les instàncies "addicionals" pocs segons després de
  # llançar-les. Forcem que el bastió es creï primer perquè sigui la instància
  # "principal" que es conserva, i així la seva Elastic IP (aws_eip_association)
  # es pugui assignar correctament.
  depends_on = [aws_instance.bastion]

  tags = {
    Name = "${var.project_name}-private-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Bucket S3 privat per emmagatzemar totes les claus públiques (.pub)
#
# NOTA D'ENTORN: en aquest laboratori (AWS Academy / voclabs) una Service
# Control Policy (SCP) denega explícitament s3:GetBucketObjectLockConfiguration.
# El recurs natiu aws_s3_bucket fa aquesta crida durant la lectura i falla amb
# AccessDenied. Per això el bucket es crea amb la CLI d'AWS (idempotent) i la
# resta (bloqueig públic, ownership i objectes) es gestiona amb els recursos
# de Terraform corresponents, que sí que estan permesos per la SCP.
# ---------------------------------------------------------------------------
locals {
  s3_bucket_name = "${var.project_name}-keys-${data.aws_caller_identity.current.account_id}"
}

resource "terraform_data" "s3_bucket" {
  triggers_replace = {
    bucket = local.s3_bucket_name
    region = var.region
  }

  provisioner "local-exec" {
    command = <<-EOT
      export PATH="$HOME/.local/bin:$HOME/bin:/usr/local/bin:$PATH"
      if aws s3api head-bucket --bucket "${local.s3_bucket_name}" 2>/dev/null; then
        echo "Bucket ${local.s3_bucket_name} ja existeix"
      else
        aws s3api create-bucket \
          --bucket "${local.s3_bucket_name}" \
          --region "${var.region}" \
          --create-bucket-configuration LocationConstraint="${var.region}"
      fi
    EOT
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      export PATH="$HOME/.local/bin:$HOME/bin:/usr/local/bin:$PATH"
      aws s3 rm "s3://${self.triggers_replace.bucket}" --recursive 2>/dev/null || true
      aws s3api delete-bucket --bucket "${self.triggers_replace.bucket}" --region "${self.triggers_replace.region}" 2>/dev/null || true
    EOT
  }
}

# Bloqueig total de l'accés públic del bucket.
resource "aws_s3_bucket_public_access_block" "keys" {
  bucket     = local.s3_bucket_name
  depends_on = [terraform_data.s3_bucket]

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "keys" {
  bucket     = local.s3_bucket_name
  depends_on = [terraform_data.s3_bucket]

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Pujada de les claus públiques (bastió + N privades).
resource "aws_s3_object" "bastion_pub" {
  bucket     = local.s3_bucket_name
  key        = "bastion.pub"
  content    = tls_private_key.bastion.public_key_openssh
  depends_on = [terraform_data.s3_bucket]
}

resource "aws_s3_object" "private_pub" {
  count      = var.private_instance_count
  bucket     = local.s3_bucket_name
  key        = "private-${count.index + 1}.pub"
  content    = tls_private_key.private[count.index].public_key_openssh
  depends_on = [terraform_data.s3_bucket]
}

# ---------------------------------------------------------------------------
# Fitxer de configuració SSH dinàmic (ssh_config_per_connectar.txt)
# ---------------------------------------------------------------------------
resource "local_file" "ssh_config" {
  content = templatefile("${path.module}/ssh_config.tpl", {
    bastion_ip  = aws_eip.bastion.public_ip
    private_ips = aws_instance.private[*].private_ip
  })
  filename = "${path.module}/ssh_config_per_connectar.txt"
}
