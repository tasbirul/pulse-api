# The bucket comes from backend.hcl and the state key from the environment's
# .s3.tfbackend file, so staging and production never share state:
#   terraform init -reconfigure -backend-config=backend.hcl -backend-config=production.s3.tfbackend
#   terraform plan -var-file=production.tfvars
terraform {
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
