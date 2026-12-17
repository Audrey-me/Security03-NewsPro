terraform {
  required_version = ">= 1.11" # write-only arguments, used for the API keys

  # State lives in its own private bucket, created outside Terraform: versioned, encrypted, public access blocked.
  # use_lockfile stops two applies running at once (no DynamoDB table needed).
  backend "s3" {
    bucket       = "newspro-tfstate-434514414684"
    key          = "newspro/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}
