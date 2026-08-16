##############################################################################
# Remote state
#
# Commented out for the first apply: the bucket and lock table must exist before
# Terraform can use them, which is the usual chicken-and-egg problem. Run
# ../../bootstrap first, then uncomment this and run:
#
#   terraform init -migrate-state
#
# Why this matters even for a solo project:
#   - state contains resource IDs and sensitive attributes, so it must never be
#     committed to git
#   - DynamoDB locking prevents two applies running at once, which is how state
#     files get corrupted
#   - bucket versioning means a bad apply can be rolled back
##############################################################################

# terraform {
#   backend "s3" {
#     bucket         = "REPLACE-pulsedesk-tfstate"
#     key            = "dev/cluster.tfstate"
#     region         = "eu-west-2"
#     dynamodb_table = "pulsedesk-tfstate-lock"
#     encrypt        = true
#   }
# }


terraform {
  backend "s3" {
    bucket         = "pulsedesk-tfstate-cc933c78"
    key            = "dev/cluster.tfstate"
    region         = "eu-west-2"
    dynamodb_table = "pulsedesk-tfstate-lock"
    encrypt        = true
  }
}
