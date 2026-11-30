###############################################################################
# Pt1.5 - Infraestructura AWS amb Terraform
#
# Crea una VPC, 2 subxarxes públiques i 2 de privades, un Internet Gateway,
# un Security Group, instàncies EC2 (públiques i privades) i un bucket S3
# condicional.
###############################################################################

# ---------------------------------------------------------------------------
# Zones de disponibilitat disponibles a la regió
# ---------------------------------------------------------------------------
data "aws_availability_zones" "available" {
  state = "available"
}

# ---------------------------------------------------------------------------
# Compte AWS actual (per generar un nom de bucket únic)
# ---------------------------------------------------------------------------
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
# Taula de rutes pública amb sortida a Internet a través de l'IGW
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

# ---------------------------------------------------------------------------
# Subxarxes públiques: generades amb "count" a partir de var.subnet_count.
# Els CIDR es calculen amb cidrsubnet per evitar solapaments.
# ---------------------------------------------------------------------------
resource "aws_subnet" "public" {
  count = var.subnet_count

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = element(data.aws_availability_zones.available.names, count.index)
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Subxarxes privades: mateix nombre que les públiques, CIDRs desplaçats per
# no solapar-se amb les públiques. No assignen IP pública.
# ---------------------------------------------------------------------------
resource "aws_subnet" "private" {
  count = var.subnet_count

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + var.subnet_count)
  availability_zone = element(data.aws_availability_zones.available.names, count.index)

  tags = {
    Name = "${var.project_name}-private-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Associació de les subxarxes públiques a la taula de rutes pública
# ---------------------------------------------------------------------------
resource "aws_route_table_association" "public" {
  count = var.subnet_count

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ---------------------------------------------------------------------------
# Security Group de les instàncies EC2
# ---------------------------------------------------------------------------
resource "aws_security_group" "ec2" {
  name        = "${var.project_name}-ec2-sg"
  description = "Grup de seguretat per a les instancies EC2"
  vpc_id      = aws_vpc.main.id

  # HTTP (port 80) des de qualsevol IP
  ingress {
    description = "HTTP des de qualsevol IP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH (port 22) només des de la xarxa definida a var.my_ip
  ingress {
    description = "SSH nomes des de la IP permesa"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  # ICMP només des de dins de la VPC (var.vpc_cidr)
  ingress {
    description = "ICMP nomes intern a la VPC"
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = [var.vpc_cidr]
  }

  # Tot el trànsit de sortida cap a qualsevol IP
  egress {
    description = "Tot el transit de sortida"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-ec2-sg"
  }
}

# ---------------------------------------------------------------------------
# Instàncies EC2 públiques: var.instance_count per cada subxarxa pública,
# amb IP pública assignada.
# ---------------------------------------------------------------------------
resource "aws_instance" "public" {
  count = var.instance_count * var.subnet_count

  ami                         = var.instance_ami
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public[floor(count.index / var.instance_count)].id
  vpc_security_group_ids      = [aws_security_group.ec2.id]
  associate_public_ip_address = true

  # Garanteix que les rutes públiques estiguin associades abans de llançar
  # les instàncies públiques.
  depends_on = [aws_route_table_association.public]

  tags = {
    Name = "${var.project_name}-public-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Instàncies EC2 privades: var.instance_count per cada subxarxa privada,
# sense IP pública.
# ---------------------------------------------------------------------------
resource "aws_instance" "private" {
  count = var.instance_count * var.subnet_count

  ami                    = var.instance_ami
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private[floor(count.index / var.instance_count)].id
  vpc_security_group_ids = [aws_security_group.ec2.id]

  tags = {
    Name = "${var.project_name}-private-${count.index + 1}"
  }
}

# ---------------------------------------------------------------------------
# Bucket S3 condicional: es crea només si var.create_s3_bucket és true.
# El nom inclou var.project_name en minúscules i l'ID del compte perquè
# sigui únic globalment.
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "main" {
  count = var.create_s3_bucket ? 1 : 0

  bucket = "${lower(var.project_name)}-bucket-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name = "${lower(var.project_name)}-bucket"
  }
}
