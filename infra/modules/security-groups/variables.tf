variable "name_prefix" {
  description = "Prefix applied to every resource name."
  type        = string
}

variable "vpc_id" {
  description = "VPC in which to create the security groups."
  type        = string
}

variable "admin_cidrs" {
  description = <<-EOT
    CIDR blocks permitted SSH and Kubernetes API access.

    Set this to your own address with a /32 suffix. Find it with:
      curl -s https://checkip.amazonaws.com

    Never use 0.0.0.0/0 here: port 22 open to the internet is scanned by
    automated bots within minutes.
  EOT
  type        = list(string)

  validation {
    condition     = !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "admin_cidrs must not include 0.0.0.0/0. Use your own address, e.g. [\"203.0.113.4/32\"]."
  }
}

variable "nodeport_cidrs" {
  description = <<-EOT
    CIDR blocks permitted to reach NodePort services (30000-32767).

    Defaults to the admin CIDRs. Widen this only when a load balancer needs to
    reach the nodes, and prefer referencing the load balancer's security group
    over opening a CIDR range.
  EOT
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default     = {}
}
