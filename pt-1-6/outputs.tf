###############################################################################
# Pt1.6 - Outputs del desplegament
###############################################################################

# IP elàstica (pública) del Bastion Host.
output "bastion_eip" {
  description = "IP elàstica (pública) del Bastion Host"
  value       = aws_eip.bastion.public_ip
}

# Llista de les IPs privades de les N instàncies privades.
output "private_ips" {
  description = "IPs privades de les instàncies EC2 privades"
  value       = aws_instance.private[*].private_ip
}

# Detall de les instàncies privades (nom + IP privada), útil per a la verificació.
output "private_instances" {
  description = "Nom i IP privada de cada instància EC2 privada"
  value = [
    for instance in aws_instance.private : {
      name       = instance.tags["Name"]
      private_ip = instance.private_ip
    }
  ]
}

# Nom del bucket S3 que emmagatzema les claus públiques.
output "s3_bucket_name" {
  description = "Nom del bucket S3 amb les claus públiques (.pub)"
  value       = local.s3_bucket_name
}
