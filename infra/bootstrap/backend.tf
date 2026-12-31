# State lives in the bucket this stack creates. The bucket name is passed in,
# so nothing account-specific is committed:
#   terraform init -backend-config=backend.hcl
# For a brand new account: move this file aside, apply once with local state,
# put it back, then run init with -migrate-state.
terraform {
  backend "s3" {
    key          = "bootstrap/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
