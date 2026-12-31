terraform {
  # 1.11 is the first version where S3 can lock state by itself, without DynamoDB.
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "pulse-api"
      ManagedBy = "terraform"
      Stack     = "bootstrap"
    }
  }
}
