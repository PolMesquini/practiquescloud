###############################################################################
# Pt1.5 - Outputs
###############################################################################

# IDs, IPs públiques i IPs privades de totes les instàncies EC2.
output "instances" {
  description = "IDs i IPs (pública i privada) de totes les instàncies"
  value = {
    public = [
      for instance in aws_instance.public : {
        id         = instance.id
        public_ip  = instance.public_ip
        private_ip = instance.private_ip
      }
    ]
    private = [
      for instance in aws_instance.private : {
        id         = instance.id
        public_ip  = instance.public_ip
        private_ip = instance.private_ip
      }
    ]
  }
}

# Nom del bucket S3. Protegit amb la condició per no accedir a un element
# inexistent quan var.create_s3_bucket és false.
output "s3_bucket_name" {
  description = "Nom del bucket S3 (null si no s'ha creat)"
  value       = var.create_s3_bucket ? aws_s3_bucket.main[0].bucket : null
}
