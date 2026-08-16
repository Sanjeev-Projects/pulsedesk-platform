##############################################################################
# Development cluster
#
# Composes the three modules into a working environment. No resources are
# declared directly here — the environment layer's job is wiring and
# configuration, so that a second environment is a copy of this file with
# different values rather than a fork of the modules.
##############################################################################

locals {
  tags = {
    Project     = "pulsedesk"
    Environment = "dev"
    ManagedBy   = "terraform"
    # Makes it obvious in the console which resources are safe to destroy.
    Ephemeral = "true"
  }
}

module "vpc" {
  source = "../../modules/vpc"

  name_prefix  = var.name_prefix
  vpc_cidr     = "10.0.0.0/16"
  subnet_count = 2
  tags         = local.tags
}

module "security_groups" {
  source = "../../modules/security-groups"

  name_prefix = var.name_prefix
  vpc_id      = module.vpc.vpc_id
  admin_cidrs = var.admin_cidrs
  # NodePort access is left at the admin CIDRs for now. When an ALB is added it
  # should reference the load balancer's security group rather than a CIDR.
  nodeport_cidrs = var.admin_cidrs
  tags           = local.tags
}

module "cluster" {
  source = "../../modules/k8s-cluster"

  name_prefix = var.name_prefix
  aws_region  = var.aws_region

  subnet_ids          = module.vpc.public_subnet_ids
  control_plane_sg_id = module.security_groups.control_plane_sg_id
  worker_sg_id        = module.security_groups.worker_sg_id

  ssh_public_key = var.ssh_public_key
  k8s_version    = var.k8s_version

  control_plane_instance_type = var.control_plane_instance_type
  worker_instance_type        = var.worker_instance_type
  worker_count                = var.worker_count
  use_spot_workers            = var.use_spot_workers

  tags = local.tags
}
