# Pt1.5 — VPC, subxarxes, instàncies EC2 i bucket S3 amb Terraform

## Objectiu

Crear amb Terraform una infraestructura a AWS formada per:

- Una **VPC** amb el rang CIDR definit per variable (`10.0.0.0/16`).
- **2 subxarxes públiques** i **2 de privades** generades dinàmicament.
- Un **Internet Gateway** i una **taula de rutes** pública associada a les
  subxarxes públiques.
- Un **Security Group** amb les regles d'entrada/sortida demanades.
- **Instàncies EC2** públiques i privades distribuïdes per les subxarxes.
- Un **bucket S3** creat només si la variable `create_s3_bucket` és `true`.

## Estructura del projecte

```text
practiquescloud/
└── pt-1-5/
    ├── assets/               # Evidències (outputs i llistat d'instàncies)
    ├── README.md
    ├── main.tf               # Recursos (VPC, subxarxes, IGW, SG, EC2, S3)
    ├── variables.tf          # Les 9 variables de l'exercici
    ├── outputs.tf            # Outputs (instàncies i nom del bucket)
    └── provider.tf           # Provider AWS (region = var.region)
```

## Variables

| Variable | Tipus | Valor per defecte | Descripció |
|---|---|---|---|
| `region` | `string` | `us-east-1` | Regió AWS |
| `project_name` | `string` | `pt1-5` | Nom del projecte (tags i noms) |
| `instance_count` | `number` | `2` | Instàncies per subxarxa |
| `subnet_count` | `number` | `2` | Subxarxes per tipus (públiques i privades) |
| `instance_type` | `string` | `t3.micro` | Tipus d'instància |
| `instance_ami` | `string` | `ami-0ba6f88277b01a779` | AMI d'Amazon Linux 2023 |
| `create_s3_bucket` | `bool` | `true` | Crea el bucket S3 si és `true` |
| `vpc_cidr` | `string` | `10.0.0.0/16` | Rang CIDR de la VPC |
| `my_ip` | `string` | `0.0.0.0/0` | Xarxa permesa per SSH |

## Recursos que crea el codi

| Recurs | Com es genera | Configuració |
|---|---|---|
| VPC | `aws_vpc.main` | `var.vpc_cidr` |
| Subxarxes públiques | `aws_subnet.public` (`count = var.subnet_count`) | `cidrsubnet(vpc_cidr, 8, i)` |
| Subxarxes privades | `aws_subnet.private` (`count = var.subnet_count`) | `cidrsubnet(vpc_cidr, 8, i + subnet_count)` |
| Internet Gateway | `aws_internet_gateway.main` | associat a la VPC |
| Taula de rutes | `aws_route_table.public` | `0.0.0.0/0 → IGW` |
| Security Group | `aws_security_group.ec2` | HTTP(80), SSH(22), ICMP i egress total |
| Instàncies públiques | `aws_instance.public` (`count = instance_count * subnet_count`) | IP pública |
| Instàncies privades | `aws_instance.private` (`count = instance_count * subnet_count`) | sense IP pública |
| Bucket S3 | `aws_s3_bucket.main` (`count = create_s3_bucket ? 1 : 0`) | nom amb `project_name` en minúscules |

Els CIDR de les subxarxes es calculen amb `cidrsubnet`, de manera que no se
solapen mai entre si: públiques `10.0.0.0/24` i `10.0.1.0/24`, privades
`10.0.2.0/24` i `10.0.3.0/24`.

## Passos de desplegament

Des de la carpeta `pt-1-5`:

```bash
# 1. Inicialitzar i descarregar el provider
terraform init

# 2. Validar format i configuració
terraform fmt -check
terraform validate

# 3. Revisar el pla
terraform plan -out=tfplan

# 4. Aplicar el pla
terraform apply tfplan
```

## Verificació

```bash
terraform output
terraform output instances
terraform output s3_bucket_name
```

## Resultat del desplegament

Desplegament realitzat a `us-east-1` el **30 de novembre de 2026**:

| Recurs | Identificador |
|---|---|
| VPC | `vpc-0c2ec53ffa520b770` |
| Internet Gateway | `igw-0cf061d488d28b8db` |
| Taula de rutes | `rtb-055bde5c5b25fb9d9` |
| Security Group | `sg-040d77bc132da221e` |
| Subxarxa pública 1 | `subnet-0436bf6dc4736bcd5` · `10.0.0.0/24` |
| Subxarxa pública 2 | `subnet-0505f3d8aa92feefc` · `10.0.1.0/24` |
| Subxarxa privada 1 | `subnet-03647519b70663460` · `10.0.2.0/24` |
| Subxarxa privada 2 | `subnet-006f0579c12242a55` · `10.0.3.0/24` |
| Bucket S3 | `pt1-5-bucket-822824181089` |

### Instàncies públiques (amb IP pública)

| Nom | ID | IP privada | IP pública |
|---|---|---|---|
| `pt1-5-public-1` | `i-0c66f770df99b05ca` | `10.0.0.240` | `44.212.2.149` |
| `pt1-5-public-2` | `i-0825bb5348149dd18` | `10.0.0.233` | `100.53.90.137` |
| `pt1-5-public-3` | `i-04e2ab88c93917a0f` | `10.0.1.210` | `100.53.176.146` |
| `pt1-5-public-4` | `i-08430c22a02e5e9ac` | `10.0.1.97` | `3.87.92.180` |

### Instàncies privades (sense IP pública)

| Nom | ID | IP privada | IP pública |
|---|---|---|---|
| `pt1-5-private-1` | `i-00937c4bc7cb77e0c` | `10.0.2.22` | — |
| `pt1-5-private-2` | `i-000beeea312559277` | `10.0.2.77` | — |
| `pt1-5-private-3` | `i-0c3849ed69d875da7` | `10.0.3.242` | — |
| `pt1-5-private-4` | `i-000ae1a09ae86fb25` | `10.0.3.127` | — |

L'output `instances` retorna, per a cada instància, el seu `id`, la
`public_ip` (buida en les privades) i la `private_ip`. El fitxer
`assets/terraform-output.txt` conté la sortida completa de `terraform output`
i `assets/instances.txt` el llistat d'instàncies obtingut amb la CLI d'AWS.

## Nota: limitació d'AWS Academy amb el bucket S3

A AWS Academy Learner Lab, una *Service Control Policy* (SCP) denega l'acció
`s3:GetBucketObjectLockConfiguration`. El provider d'AWS llegeix aquesta
configuració en fer el *refresh* del recurs `aws_s3_bucket`, de manera que
Terraform mostra un error de lectura tot i que el bucket **sí que es crea
correctament** (es pot comprovar amb `aws s3api list-buckets` o a la consola).

El codi (`count = var.create_s3_bucket ? 1 : 0`) i l'output protegit
(`var.create_s3_bucket ? aws_s3_bucket.main[0].bucket : null`) són correctes:
amb `create_s3_bucket = false` no es crea cap bucket i l'output retorna `null`
sense errors.

## Neteja dels recursos

Per la limitació de la SCP descrita a dalt, primer cal esborrar el bucket S3 a
mà i després destruir la resta:

```bash
# 1. Esborrar el bucket (la SCP impedeix que Terraform el llegeixi)
aws s3api delete-bucket --bucket pt1-5-bucket-822824181089

# 2. Destruir la resta de recursos
terraform destroy
```

## Autor

Pol Mesquini — pràctica de cloud, curs 2026-2027.
