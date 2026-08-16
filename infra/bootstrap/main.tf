##############################################################################
# Remote state bootstrap
#
# Creates the S3 bucket and DynamoDB table that hold Terraform state for every
# other environment. Run this once, before anything else.
#
# This directory keeps its own local state, because it cannot store state in
# the bucket it is creating. That local state file matters little — if it is
# lost, import the two resources rather than recreating them.
#
#   cd infra/bootstrap
#   terraform init
#   terraform apply
#
# Then uncomment the backend block in environments/dev/backend.tf, substitute
# the bucket name from the output, and run:
#
#   terraform init -migrate-state
##############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  type    = string
  default = "eu-west-2"
}

variable "name_prefix" {
  type    = string
  default = "pulsedesk"
}

# S3 bucket names are globally unique across all AWS accounts, so a fixed name
# will collide. A random suffix avoids that without requiring the account ID to
# be hardcoded.
resource "random_id" "suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "state" {
  bucket = "${var.name_prefix}-tfstate-${random_id.suffix.hex}"

  # Deliberately not force_destroy. Terraform state should be difficult to
  # delete by accident: losing it means losing track of every resource
  # Terraform manages.
  tags = {
    Project   = var.name_prefix
    Purpose   = "terraform-state"
    ManagedBy = "terraform"
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  # Every state write becomes a new version, so a corrupted or truncated state
  # file can be rolled back to the previous one.
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  # State files contain resource IDs and any sensitive attributes Terraform has
  # recorded. Public exposure would be a serious leak.
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "lock" {
  name         = "${var.name_prefix}-tfstate-lock"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Project   = var.name_prefix
    Purpose   = "terraform-state-lock"
    ManagedBy = "terraform"
  }
}

output "state_bucket" {
  description = "Bucket name to put in the backend block."
  value       = aws_s3_bucket.state.id
}

output "lock_table" {
  description = "DynamoDB table name to put in the backend block."
  value       = aws_dynamodb_table.lock.name
}

output "backend_config" {
  description = "Paste this into environments/dev/backend.tf."
  value       = <<-EOT

    terraform {
      backend "s3" {
        bucket         = "${aws_s3_bucket.state.id}"
        key            = "dev/cluster.tfstate"
        region         = "${var.aws_region}"
        dynamodb_table = "${aws_dynamodb_table.lock.name}"
        encrypt        = true
      }
    }

  EOT
}
