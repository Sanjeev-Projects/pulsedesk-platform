variable "aws_region" {
  description = "AWS region. eu-west-2 is London."
  type        = string
  default     = "eu-west-2"
}

variable "name_prefix" {
  description = "Prefix applied to every resource name."
  type        = string
  default     = "pulsedesk"
}

variable "admin_cidrs" {
  description = <<-EOT
    Your public IP with a /32 suffix, permitted SSH and Kubernetes API access.

    Find it with:
      curl -s https://checkip.amazonaws.com

    Most home connections change IP periodically; re-run apply when yours does.
  EOT
  type        = list(string)
}

variable "ssh_public_key" {
  description = "Contents of your SSH public key file."
  type        = string
}

variable "k8s_version" {
  description = "Kubernetes minor version."
  type        = string
  default     = "1.31"
}

variable "control_plane_instance_type" {
  description = "Control plane instance type. kubeadm requires at least 2 vCPUs."
  type        = string
  default     = "t3.medium"
}

variable "worker_instance_type" {
  description = "Worker instance type."
  type        = string
  default     = "t3.small"
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2
}

variable "use_spot_workers" {
  description = "Run workers on spot instances, roughly 70% cheaper."
  type        = bool
  default     = true
}
