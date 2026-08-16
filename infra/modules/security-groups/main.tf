##############################################################################
# Security groups
#
# Separate groups per role rather than one permissive group. The port lists are
# taken from the kubeadm documentation — getting these wrong is the most common
# cause of a cluster that initialises but where nodes never reach Ready, and
# the symptoms (CoreDNS pending, kubectl logs timing out) point nowhere useful.
##############################################################################

locals {
  # Terraform cannot reference one variable in another's default, so the
  # fallback is resolved here instead.
  nodeport_cidrs = length(var.nodeport_cidrs) > 0 ? var.nodeport_cidrs : var.admin_cidrs
}

# ---------------------------------------------------------------------------
# Control plane
# ---------------------------------------------------------------------------
resource "aws_security_group" "control_plane" {
  name        = "${var.name_prefix}-control-plane"
  description = "Kubernetes control plane node"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-control-plane"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# SSH, restricted to the operator's address. A 0.0.0.0/0 rule on port 22 is
# scanned by automated bots within minutes of the instance coming up.
resource "aws_security_group_rule" "cp_ssh" {
  security_group_id = aws_security_group.control_plane.id
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.admin_cidrs
  description       = "SSH from operator"
}

# The Kubernetes API. Also restricted to the operator: this is what kubectl and
# a local ArgoCD talk to.
resource "aws_security_group_rule" "cp_api_admin" {
  security_group_id = aws_security_group.control_plane.id
  type              = "ingress"
  from_port         = 6443
  to_port           = 6443
  protocol          = "tcp"
  cidr_blocks       = var.admin_cidrs
  description       = "Kubernetes API from operator"
}

# Workers also need the API server to register and to watch for assigned pods.
resource "aws_security_group_rule" "cp_api_from_workers" {
  security_group_id        = aws_security_group.control_plane.id
  type                     = "ingress"
  from_port                = 6443
  to_port                  = 6443
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.worker.id
  description              = "Kubernetes API from workers"
}

# etcd. Only ever reached by the control plane itself, so the source is this
# same group. Exposing etcd more widely is equivalent to handing over the
# entire cluster: it holds every Secret in plaintext.
resource "aws_security_group_rule" "cp_etcd" {
  security_group_id = aws_security_group.control_plane.id
  type              = "ingress"
  from_port         = 2379
  to_port           = 2380
  protocol          = "tcp"
  self              = true
  description       = "etcd client and peer"
}

# kubelet, scheduler and controller-manager. Reached by the API server for
# `kubectl logs`, `exec` and metrics scraping.
resource "aws_security_group_rule" "cp_kubelet" {
  security_group_id = aws_security_group.control_plane.id
  type              = "ingress"
  from_port         = 10250
  to_port           = 10260
  protocol          = "tcp"
  self              = true
  description       = "kubelet, scheduler, controller-manager"
}

resource "aws_security_group_rule" "cp_kubelet_from_workers" {
  security_group_id        = aws_security_group.control_plane.id
  type                     = "ingress"
  from_port                = 10250
  to_port                  = 10250
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.worker.id
  description              = "kubelet from workers"
}

# Flannel VXLAN overlay. UDP 8472 carries all pod-to-pod traffic that crosses a
# node boundary. Omitting it produces a cluster where pods on the same node can
# talk and pods on different nodes cannot — which looks like a DNS problem and
# is not.
resource "aws_security_group_rule" "cp_flannel_from_workers" {
  security_group_id        = aws_security_group.control_plane.id
  type                     = "ingress"
  from_port                = 8472
  to_port                  = 8472
  protocol                 = "udp"
  source_security_group_id = aws_security_group.worker.id
  description              = "Flannel VXLAN from workers"
}

resource "aws_security_group_rule" "cp_all_egress" {
  security_group_id = aws_security_group.control_plane.id
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "All outbound"
}

# ---------------------------------------------------------------------------
# Workers
# ---------------------------------------------------------------------------
resource "aws_security_group" "worker" {
  name        = "${var.name_prefix}-worker"
  description = "Kubernetes worker node"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-worker"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group_rule" "worker_ssh" {
  security_group_id = aws_security_group.worker.id
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.admin_cidrs
  description       = "SSH from operator"
}

# kubelet, so the API server can serve logs and exec.
resource "aws_security_group_rule" "worker_kubelet_from_cp" {
  security_group_id        = aws_security_group.worker.id
  type                     = "ingress"
  from_port                = 10250
  to_port                  = 10250
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.control_plane.id
  description              = "kubelet from control plane"
}

resource "aws_security_group_rule" "worker_kubelet_self" {
  security_group_id = aws_security_group.worker.id
  type              = "ingress"
  from_port         = 10250
  to_port           = 10250
  protocol          = "tcp"
  self              = true
  description       = "kubelet between workers"
}

# NodePort range. Ingress controllers land here, and this is how the ALB will
# reach the cluster once it is added.
resource "aws_security_group_rule" "worker_nodeport" {
  security_group_id = aws_security_group.worker.id
  type              = "ingress"
  from_port         = 30000
  to_port           = 32767
  protocol          = "tcp"
  cidr_blocks       = local.nodeport_cidrs
  description       = "NodePort services"
}

resource "aws_security_group_rule" "worker_flannel_self" {
  security_group_id = aws_security_group.worker.id
  type              = "ingress"
  from_port         = 8472
  to_port           = 8472
  protocol          = "udp"
  self              = true
  description       = "Flannel VXLAN between workers"
}

resource "aws_security_group_rule" "worker_flannel_from_cp" {
  security_group_id        = aws_security_group.worker.id
  type                     = "ingress"
  from_port                = 8472
  to_port                  = 8472
  protocol                 = "udp"
  source_security_group_id = aws_security_group.control_plane.id
  description              = "Flannel VXLAN from control plane"
}

resource "aws_security_group_rule" "worker_all_egress" {
  security_group_id = aws_security_group.worker.id
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "All outbound"
}
