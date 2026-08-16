variable "name_prefix" {
  description = "Prefix applied to every resource name."
  type        = string
}

variable "aws_region" {
  description = "AWS region. Used to build the SSM parameter ARN and in user-data."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets to place nodes in. The control plane uses the first; workers are spread across all."
  type        = list(string)
}

variable "control_plane_sg_id" {
  description = "Security group for the control plane."
  type        = string
}

variable "worker_sg_id" {
  description = "Security group for workers."
  type        = string
}

variable "ssh_public_key" {
  description = <<-EOT
    SSH public key for node access, e.g. the contents of ~/.ssh/id_ed25519.pub

    Generate one with:
      ssh-keygen -t ed25519 -f ~/.ssh/pulsedesk -C "pulsedesk-cluster"
  EOT
  type        = string
}

variable "k8s_version" {
  description = <<-EOT
    Kubernetes minor version, e.g. "1.31". Used to select the pkgs.k8s.io apt
    repository. Check the currently supported versions before changing:
    https://kubernetes.io/releases/
  EOT
  type        = string
  default     = "1.31"

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.k8s_version))
    error_message = "k8s_version must be a minor version like \"1.31\", not a patch version."
  }
}

variable "pod_cidr" {
  description = <<-EOT
    Pod network CIDR.

    Must not overlap the VPC CIDR. Flannel's published manifest expects
    10.244.0.0/16 — changing this without also patching that manifest produces
    a cluster where pods receive addresses the overlay cannot route.
  EOT
  type        = string
  default     = "10.244.0.0/16"
}

variable "control_plane_instance_type" {
  description = <<-EOT
    Control plane instance type.

    kubeadm requires at least 2 vCPUs and will fail its preflight check below
    that. t3.medium (2 vCPU, 4GB) is the practical floor once etcd, the API
    server, scheduler and controller-manager are running.
  EOT
  type        = string
  default     = "t3.medium"
}

variable "worker_instance_type" {
  description = "Worker instance type. t3.small (2 vCPU, 2GB) suits small workloads."
  type        = string
  default     = "t3.small"
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2

  validation {
    condition     = var.worker_count >= 1 && var.worker_count <= 6
    error_message = "worker_count must be between 1 and 6."
  }
}

variable "control_plane_disk_gb" {
  description = "Root volume size for the control plane, in GB."
  type        = number
  default     = 30
}

variable "worker_disk_gb" {
  description = "Root volume size for workers, in GB. Container images consume this quickly."
  type        = number
  default     = 20
}

variable "use_spot_workers" {
  description = <<-EOT
    Run workers as spot instances, roughly 70% cheaper.

    Safe for workers: a reclaimed node causes pods to reschedule. The control
    plane deliberately stays on-demand, since losing it means rebuilding the
    cluster.
  EOT
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default     = {}
}
