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
    │   └── screenshots/             # Captures de pantalla REALS (PNG) de verificació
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

# 2. Validar la configuració
terraform validate

# 3. Revisar el pla
terraform plan -out=tfplan

# 4. Aplicar el desplegament
terraform apply -auto-approve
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

## Verificació (captures de pantalla REALS)

Totes les captures són **pantallades reals** de la finestra de terminal (WSL)
executant els comandaments, desades a `assets/screenshots/` (PNG):

| # | Captura | Què mostra |
|---|---|---|
| 01 | `01-terraform-init.png` | `terraform init` (descarrega dels proveïdors: aws, tls, local) |
| 02 | `02-terraform-validate.png` | `terraform validate` → *Success! The configuration is valid.* |
| 03 | `03-terraform-plan.png` | `terraform plan` → **Plan: 35 to add, 0 to change, 0 to destroy** |
| 04 | `04-terraform-apply.png` | `terraform apply -auto-approve` (creació de la infraestructura) |
| 05 | `05-terraform-output.png` | `terraform output` (EIP del bastió + bucket S3) |
| 06 | `06-setup-ssh.png` | `./setup_ssh.sh` (mou les claus `.pem` i actualitza `~/.ssh/config`) |
| 07 | `07-ssh-bastion.png` | **Connexió SSH real al Bastion Host** (hostname, usuari i OS) |
| 08 | `08-ssh-config.png` | Contingut de `ssh_config_per_connectar.txt` i del bloc `~/.ssh/config` |
| 09 | `09-ssh-private-proxyjump.png` | **ProxyJump real**: salta pel bastió i intenta arribar a `private-1` |
| 10 | `10-aws-instances.png` | `aws ec2 describe-instances` (bastió en execució + privades) |
| 11 | `11-aws-subnets-routes.png` | Subxarxes (CIDR + AZ) i taules de rutes (pública→IGW, privada→NAT) |
| 12 | `12-aws-keys-s3-nat.png` | Key pairs, objectes del bucket S3 i NAT Gateway |

### Desplegament amb Terraform

**01 · `terraform init`** — descarrega dels proveïdors (`aws`, `tls`, `local`):

![terraform init](assets/screenshots/01-terraform-init.png)

**02 · `terraform validate`** — la configuració és vàlida:

![terraform validate](assets/screenshots/02-terraform-validate.png)

**03 · `terraform plan`** — 35 recursos a crear:

![terraform plan](assets/screenshots/03-terraform-plan.png)

**04 · `terraform apply -auto-approve`** — creació de la infraestructura:

![terraform apply](assets/screenshots/04-terraform-apply.png)

**05 · `terraform output`** — EIP del bastió + bucket S3:

![terraform output](assets/screenshots/05-terraform-output.png)

### Configuració i connexió SSH

**06 · `./setup_ssh.sh`** — mou les claus `.pem` i actualitza `~/.ssh/config`:

![setup_ssh.sh](assets/screenshots/06-setup-ssh.png)

**07 · `ssh bastion`** — connexió SSH real al Bastion Host:

![ssh bastion](assets/screenshots/07-ssh-bastion.png)

**08 · configuració SSH generada** — `ssh_config_per_connectar.txt` i bloc `~/.ssh/config`:

![ssh config](assets/screenshots/08-ssh-config.png)

**09 · `ssh -v private-1` (ProxyJump)** — salta pel bastió cap a la privada:

![ssh private proxyjump](assets/screenshots/09-ssh-private-proxyjump.png)

### Verificació a AWS

**10 · `aws ec2 describe-instances`** — bastió en execució + privades:

![aws instances](assets/screenshots/10-aws-instances.png)

**11 · subxarxes i taules de rutes** — pública→IGW, privada→NAT:

![aws subnets routes](assets/screenshots/11-aws-subnets-routes.png)

**12 · key pairs, bucket S3 i NAT Gateway**:

![aws keys s3 nat](assets/screenshots/12-aws-keys-s3-nat.png)

Exemple real de la connexió SSH al bastió (captura 07):

```text
$ ssh bastion
== CONNEXIO AL BASTION OK ==
HOSTNAME: ip-10-0-1-113.us-west-2.compute.internal
WHOAMI: ec2-user
OS: PRETTY_NAME="Amazon Linux 2023.12.20261204"
IP: 10.0.1.113
```

Exemple real del ProxyJump (captura 09). SSH aplica la configuració
(`Setting implicit ProxyCommand from ProxyJump`), es connecta primer al bastió
(`Connecting to <EIP> port 22` … `Authenticated … using "publickey"`) i després
obre el túnel cap a la privada (`channel_connect_stdio_fwd: 10.0.2.37:22`):

```text
debug1: Setting implicit ProxyCommand from ProxyJump: ssh -v -W '[%h]:%p' bastion
debug1: Executing proxy command: exec ssh -v -W '[10.0.2.37]:22' bastion
debug1: Connecting to <bastion-eip> [<bastion-eip>] port 22.
debug1: Connection established.
debug1: Authenticated to <bastion-eip> ([<bastion-eip>]:22) using "publickey".
debug1: channel_connect_stdio_fwd: 10.0.2.37:22
```

## Notes de l'entorn de laboratori (AWS Academy / voclabs)

Aquest laboratori té dues limitacions que **no són errors del codi**:

### 1. Instàncies EC2 (procés `vocareum`)

El laboratori limita el nombre d'instàncies EC2 en execució. El procés
**Vocareum** (rol `vocareum`) termina automàticament les instàncies
"addicionals" pocs segons després de llançar-les (`Client.UserInitiatedShutdown`).

- El **Bastion Host es crea en primer lloc** (gràcies a `depends_on` sobre les
  privades) i, en ser la instància "principal", **es conserva en execució** amb
  la seva Elastic IP correctament associada.
- Les **instàncies privades** es llancen a continuació i, com que són
  "addicionals", el procés les acaba ~5-6 s després de llançar-les, sovint
  **abans que arribin a l'estat `running`**. Per això `terraform apply` mostra
  un error del tipus `unexpected state 'shutting-down'` sobre les privades i no
  pot completar els outputs `private_ips` ni generar `ssh_config_per_connectar.txt`.
- Conseqüència pràctica: el **ProxyJump funciona** (es connecta al bastió i obre
  el túnel cap a la privada, vegeu la captura 09), però el **salt final a la
  privada no es pot completar** perquè la instància ja ha estat terminada pel
  laboratori.

El codi és correcte i escala a N instàncies; la limitació és exclusiva de
l'entorn de laboratori.

### 2. Bucket S3 (Service Control Policy)

Una *Service Control Policy* (SCP) denega `s3:GetBucketObjectLockConfiguration`.
El recurs natiu `aws_s3_bucket` la crida durant la lectura i falla amb
`AccessDenied`. Per això:

- El bucket es crea amb la **CLI d'AWS** (recurs `terraform_data` +
  `local-exec`, idempotent).
- La resta (bloqueig públic `aws_s3_bucket_public_access_block`,
  `aws_s3_bucket_ownership_controls` i objectes `aws_s3_object`) es gestiona amb
  els recursos de Terraform corresponents, que sí que estan permesos per la SCP.
- El `local-exec` afegeix `export PATH="$HOME/.local/bin:..."` perquè la CLI
  `aws` (instal·lada a `~/.local/bin` via `pip --user`) sigui visible per al
  `/bin/sh` que executa Terraform.

## Estat actual del desplegament

Resultat del desplegament real verificat (regió `us-west-2`, compte
`822824181089`):

| Element | Valor |
|---|---|
| Bastion Host | `running` · EIP **184.35.152.161** · IP privada `10.0.1.138` |
| NAT Gateway | `available` · EIP pròpia a la subxarxa pública |
| Bucket S3 | `pt1-6-keys-822824181089` amb `bastion.pub`, `private-1.pub`, `private-2.pub` |
| Key pairs | `pt1-6-bastion`, `pt1-6-private-1`, `pt1-6-private-2` |
| Subxarxes | `10.0.1.0/24` (pública), `10.0.2.0/24` i `10.0.3.0/24` (privades, AZ rotades) |
| Instàncies privades | terminades pel laboratori (vocareum) |

> La IP de sortida del laboratori pot rotar (81.42.248.211 / 88.30.52.255 /
> 92.189.204.83…). Per fer les captures SSH es va afegir temporalment la IP
> actual al Security Group del bastió i es va revertir després.

## Neteja

```bash
# Recorda passar les mateixes variables que a l'apply
terraform destroy -auto-approve
```

> ⚠️ La infraestructura es deixa **en execució** a propòsit per poder-la
> inspeccionar. Executa `terraform destroy` quan ja no la necessitis (eliminarà
> la VPC, el NAT, el bastió, el bucket S3 i tota la resta).

## Higiene Git

El fitxer `.gitignore` protegeix:

- Estat local de Terraform: `.terraform/`, `*.tfstate`, `*.tfstate.*`, `*.tfplan`, `tfplan`
- Claus i secrets: `*.pem`, `*.key`, `terraform.tfvars`, `*.auto.tfvars`
- Fitxers generats: `ssh_config_per_connectar.txt`
