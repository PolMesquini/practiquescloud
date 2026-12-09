# Pt1.6 — Arquitectura de xarxa segura a AWS amb Terraform (Bastion Host + ProxyJump)

## Objectiu

Desplegar amb **Terraform** una arquitectura de xarxa segura i escalable a AWS
formada per:

- Una **VPC** (`10.0.0.0/16`) amb resolució DNS activa.
- **1 subxarxa pública** (`10.0.1.0/24`) amb un **Internet Gateway**.
- **N subxarxes privades** (controlades per `private_instance_count`), amb els
  CIDR calculats dinàmicament amb `cidrsubnet()` i rotades entre Zones de
  Disponibilitat (AZ).
- **1 NAT Gateway** (amb EIP pròpia) per a l'accés sortint de les privades.
- **1 Bastion Host** (EC2 públic amb **Elastic IP** fixa).
- **N instàncies EC2 privades** (sense IP pública, cadascuna a la seva subxarxa
  i amb la seva pròpia clau SSH).
- **Security Groups** que aïllen el bastió i les privades (SSH restringit).
- Generació dinàmica de **1 + N parells de claus SSH** i un **bucket S3 privat**
  que n'emmagatzema les claus públiques.
- Accés transparent a les privades mitjançant **ProxyJump** des de la màquina
  local, automatitzat amb un script `setup_ssh.sh`.

## Arquitectura

```text
                             Internet
                                │
                         ┌──────▼──────┐
                         │ Internet GW │
                         └──────┬──────┘
                                │
        ┌───────────────────────┴────────────────────────┐
        │               VPC 10.0.0.0/16                  │
        │                                                 │
        │   ┌──────────────────────────┐                 │
        │   │ Subxarxa pública         │                 │
        │   │ 10.0.1.0/24              │                 │
        │   │                          │                 │
        │   │  Bastion Host (EIP fixa) │── SSH (22) ──┐  │
        │   │  NAT Gateway (EIP)       │               │  │
        │   └────────────┬─────────────┘               │  │
        │                │ (trànsit sortint)           │  │
        │   ┌────────────▼──────────────────────────┐  │  │
        │   │ Subxarxes privades (N, rotades per AZ) │  │  │
        │   │  10.0.2.0/24  → private-1             │◄─┘  │
        │   │  10.0.3.0/24  → private-2             │     │
        │   └───────────────────────────────────────┘     │
        └─────────────────────────────────────────────────┘

   Màquina local
      ssh private-N  ──ProxyJump──►  bastion  ──SSH──►  private-N
```

## Estructura del projecte

```text
practiquescloud/
└── pt-1-6/
    ├── assets/
    │   └── screenshots/             # Captures de pantalla (PNG) de verificació
    ├── README.md
    ├── main.tf                      # Recursos (VPC, subxarxes, NAT, EC2, SG, claus, S3)
    ├── variables.tf                 # Variables tipades amb descripció
    ├── outputs.tf                   # Outputs (EIP del bastió, IPs privades, bucket)
    ├── provider.tf                  # Providers AWS, TLS i Local
    ├── ssh_config.tpl               # Plantilla de configuració SSH dinàmica
    └── setup_ssh.sh                 # Script d'automatització local (idempotent)
```

## Variables

| Variable | Tipus | Valor per defecte | Descripció |
|---|---|---|---|
| `region` | `string` | `us-west-2` | Regió AWS |
| `project_name` | `string` | `pt1-6` | Nom del projecte (tags i noms) |
| `private_instance_count` | `number` | `2` | Nombre d'instàncies privades (i subxarxes privades) |
| `instance_type` | `string` | `t3.micro` | Tipus d'instància EC2 |
| `instance_ami` | `string` | `ami-06c835a3034dd8168` | AMI Amazon Linux 2023 (us-west-2) |
| `vpc_cidr` | `string` | `10.0.0.0/16` | Rang CIDR de la VPC |
| `allowed_ip` | `string` | `81.42.248.211/32` | IP permesa per SSH al bastió |

> **Escalabilitat:** canvia `private_instance_count` per desplegar més o menys
> instàncies privades. Les subxarxes, les claus i les entrades SSH es generen
> automàticament per a cada valor de N.

## Recursos que crea el codi

| Recurs | Com es genera | Detall |
|---|---|---|
| VPC | `aws_vpc.main` | `10.0.0.0/16`, DNS support + hostnames actius |
| Subxarxa pública | `aws_subnet.public` | `cidrsubnet(vpc_cidr, 8, 1)` = `10.0.1.0/24` |
| Subxarxes privades | `aws_subnet.private[count]` | `cidrsubnet(vpc_cidr, 8, i+2)` = `10.0.2.0/24`, `10.0.3.0/24`… amb rotació d'AZ (`%`) |
| Internet Gateway | `aws_internet_gateway.main` | associat a la VPC |
| Taula de rutes pública | `aws_route_table.public` | `0.0.0.0/0 → IGW` |
| NAT Gateway + EIP | `aws_eip.nat` + `aws_nat_gateway.main` | a la subxarxa pública |
| Taula de rutes privada | `aws_route_table.private` | `0.0.0.0/0 → NAT`, associada a les N privades |
| Security Group bastió | `aws_security_group.bastion` | ingress SSH des de `allowed_ip`, egress SSH cap a les privades |
| Security Group privades | `aws_security_group.private` | ingress SSH des del bastió i `self = true` |
| Claus SSH (1 + N) | `tls_private_key` + `aws_key_pair` | desades en local (`local_file`, `0400`) |
| Bastion + EIP | `aws_instance.bastion` + `aws_eip` + `aws_eip_association` | IP elàstica fixa |
| Instàncies privades | `aws_instance.private[count]` | `subnet_id = aws_subnet.private[count.index].id`, sense IP pública |
| Bucket S3 privat | `aws_s3_bucket_public_access_block` + `ownership_controls` | bloqueig total d'accés públic |
| Claus públiques (.pub) | `aws_s3_object` | `bastion.pub` + `private-N.pub` |
| Config SSH dinàmica | `local_file.ssh_config` (`templatefile`) | `ssh_config_per_connectar.txt` |

## Passos de desplegament

Des de la carpeta `pt-1-6`:

```bash
# 1. Inicialitzar i descarregar els proveïdors
terraform init

# 2. Validar format i configuració
terraform fmt
terraform validate

# 3. Revisar el pla
terraform plan -out=tfplan

# 4. Aplicar el desplegament (per defecte N = 2 instàncies privades)
terraform apply tfplan

# Opcional: escalar a N = 3
terraform apply -var="private_instance_count=3"
```

En acabar, `terraform apply` genera els fitxers locals:

```text
bastion.pem
private-1.pem
private-2.pem
...
ssh_config_per_connectar.txt
```

## Configuració local (post-apply)

```bash
chmod +x setup_ssh.sh
./setup_ssh.sh
```

L'script, de manera **idempotent** (no duplica entrades):

1. Mou totes les claus `.pem` a `~/.ssh/` amb permisos `400`.
2. Afegeix el contingut de `ssh_config_per_connectar.txt` a `~/.ssh/config`
   dins d'un bloc marcat (`# >>> pt1-6 terraform (inici) / (fi)`).

## Connexions

```bash
ssh bastion        # connexió directa al bastió (per la EIP)
ssh private-1      # a través del bastió (ProxyJump)
ssh private-2
...
ssh private-N
```

La plantilla `ssh_config.tpl` genera automàticament un bloc `Host` per a cada
instància privada amb `ProxyJump bastion` i la ruta a `~/.ssh/private-N.pem`.

## Neteja

```bash
# Recorda passar les mateixes variables que a l'apply
terraform destroy -var="private_instance_count=2"
```

## Verificació (captures de pantalla reals)

Totes les captures estan a la carpeta `assets/screenshots/` (PNG):

| # | Captura | Què mostra |
|---|---|---|
| 01 | `01-terraform-init.png` | `terraform init` (descarrega dels proveïdors) |
| 02 | `02-terraform-validate.png` | `terraform validate` (configuració vàlida) |
| 03 | `03-terraform-plan.png` | `terraform plan` → **35 recursos a crear** |
| 04 | `04-terraform-apply.png` | `terraform apply` (creació de recursos) |
| 05 | `05-terraform-output.png` | `terraform output` (EIP del bastió + bucket S3) |
| 06 | `06-setup-ssh.png` | `./setup_ssh.sh` (mou les claus i actualitza `~/.ssh/config`) |
| 07 | `07-ssh-bastion.png` | **Connexió SSH real al Bastion Host** |
| 08 | `08-ssh-config.png` | Contingut de `ssh_config_per_connectar.txt` (blocs `Host` + `ProxyJump`) |
| 09 | `09-ssh-private-proxyjump.png` | **ProxyJump real** a `private-1` a través del bastió (debug SSH) |
| 10 | `10-aws-instances.png` | `aws ec2 describe-instances` (bastió en execució + privades) |
| 11 | `11-aws-subnets-routes.png` | Subxarxes (CIDR + AZ) i taules de rutes |
| 12 | `12-aws-keys-s3-nat.png` | Key pairs, objectes del bucket S3 i NAT Gateway |
| 13 | `13-terraform-destroy.png` | `terraform destroy` → **32 recursos destruïts** |

Exemple de la connexió SSH real al bastió (captura 07):

```text
$ ssh bastion
HOSTNAME: ip-10-0-1-82.us-west-2.compute.internal
WHOAMI: ec2-user
OS: PRETTY_NAME="Amazon Linux 2023.12.20261204"
PRIVATE_IP: 10.0.1.82
```

Exemple del fitxer generat `ssh_config_per_connectar.txt` (captura 08):

```text
Host bastion
    HostName 54.245.143.55
    User ec2-user
    IdentityFile ~/.ssh/bastion.pem

Host private-1
    HostName 10.0.2.4
    User ec2-user
    IdentityFile ~/.ssh/private-1.pem
    ProxyJump bastion

Host private-2
    HostName 10.0.3.113
    User ec2-user
    IdentityFile ~/.ssh/private-2.pem
    ProxyJump bastion
```

A la captura 09 es veu el **ProxyJump en acció**: SSH aplica la configuració
(`Setting implicit ProxyCommand from ProxyJump: ssh -W '[%h]:%p' bastion`),
es connecta primer al bastió (`Connecting to 54.245.143.55 port 22`) i després
obre el túnel cap a la privada (`channel_connect_stdio_fwd: 10.0.2.4:22`).

## Notes de l'entorn de laboratori (AWS Academy / voclabs)

- **Instàncies:** el laboratori limita el nombre d'instàncies EC2 que poden
  estar en execució simultània. En aquest entorn, el procés de **Vocareum**
  (rol `vocareum`) termina automàticament les instàncies addicionals pocs segons
  després de llançar-les. Per això, a la verificació real el **Bastion Host**
  queda en execució, mentre que les instàncies privades passen a l'estat
  `terminated`. El codi Terraform és correcte i escala a N instàncies; la
  limitació és exclusiva del laboratori.
- **Bucket S3:** una *Service Control Policy* (SCP) denega
  `s3:GetBucketObjectLockConfiguration`. El recurs natiu `aws_s3_bucket` la crida
  durant la lectura i falla amb `AccessDenied`. Per això el bucket es crea amb la
  CLI d'AWS (recurs `terraform_data` + `local-exec`, idempotent) i la resta
  (bloqueig públic, `ownership_controls` i objectes) es gestiona amb els recursos
  de Terraform corresponents, que sí que estan permesos.

## Higiene Git

El fitxer `.gitignore` (a l'arrel del repositori i a la carpeta) protegeix:

- Estat local de Terraform: `.terraform/`, `*.tfstate`, `*.tfstate.*`, `*.tfplan`, `tfplan`
- Claus i secrets: `*.pem`, `*.key`, `terraform.tfvars`, `*.auto.tfvars`
- Fitxers generats: `ssh_config_per_connectar.txt`
