##############################################################################
# Kubernetes cluster on EC2
#
# One control plane and a configurable number of workers, bootstrapped with
# kubeadm via user-data.
#
# Worker registration goes through SSM Parameter Store: the control plane
# publishes the join command as a SecureString, and workers poll for it. This
# avoids three worse alternatives — passing a pre-shared token through user-data
# (visible in the instance metadata and in Terraform state), SSHing between
# nodes, or requiring a manual copy-paste step that breaks automation.
##############################################################################

data "aws_ssm_parameter" "ubuntu_ami" {
  # AWS publishes canonical Ubuntu AMI IDs here, so the correct image for the
  # region is resolved at plan time rather than hardcoded. A pinned AMI ID is
  # region-specific and goes stale.
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  ssm_join_param = "/${var.name_prefix}/kubeadm/join-command"

  control_plane_user_data = templatefile(
    "${path.module}/templates/control-plane.sh.tftpl",
    {
      k8s_version     = var.k8s_version
      pod_cidr        = var.pod_cidr
      ssm_join_param  = local.ssm_join_param
      aws_region      = var.aws_region
    }
  )

  worker_user_data = templatefile(
    "${path.module}/templates/worker.sh.tftpl",
    {
      k8s_version               = var.k8s_version
      ssm_join_param            = local.ssm_join_param
      aws_region                = var.aws_region
      control_plane_private_ip  = aws_instance.control_plane.private_ip
    }
  )
}

# ---------------------------------------------------------------------------
# SSH key
# ---------------------------------------------------------------------------
resource "aws_key_pair" "cluster" {
  key_name   = "${var.name_prefix}-key"
  public_key = var.ssh_public_key

  tags = var.tags
}

# ---------------------------------------------------------------------------
# IAM — least privilege on the join parameter
# ---------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

locals {
  ssm_param_arn = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.ssm_join_param}"
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# Control plane: write only, and only to this one parameter. A wildcard on
# ssm:* would let a compromised node read every secret in the account.
data "aws_iam_policy_document" "control_plane" {
  statement {
    sid       = "PublishJoinCommand"
    actions   = ["ssm:PutParameter"]
    resources = [local.ssm_param_arn]
  }

  statement {
    sid       = "EncryptWithDefaultSsmKey"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:GenerateDataKey"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }
}

# Workers: read the join command and pull private images from ECR.
data "aws_iam_policy_document" "worker" {
  statement {
    sid       = "ReadJoinCommand"
    actions   = ["ssm:GetParameter"]
    resources = [local.ssm_param_arn]
  }

  statement {
    sid       = "DecryptWithDefaultSsmKey"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }

  statement {
    sid = "PullImagesFromEcr"

    actions = [
      "ecr:GetAuthorizationToken",
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]

    resources = ["*"]
  }
}
resource "aws_iam_role" "control_plane" {
  name               = "${var.name_prefix}-control-plane"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "control_plane" {
  name   = "join-command-write"
  role   = aws_iam_role.control_plane.id
  policy = data.aws_iam_policy_document.control_plane.json
}

resource "aws_iam_instance_profile" "control_plane" {
  name = "${var.name_prefix}-control-plane"
  role = aws_iam_role.control_plane.name
  tags = var.tags
}

resource "aws_iam_role" "worker" {
  name               = "${var.name_prefix}-worker"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "worker" {
  name   = "join-command-read"
  role   = aws_iam_role.worker.id
  policy = data.aws_iam_policy_document.worker.json
}

resource "aws_iam_instance_profile" "worker" {
  name = "${var.name_prefix}-worker"
  role = aws_iam_role.worker.name
  tags = var.tags
}

# ---------------------------------------------------------------------------
# Control plane instance
# ---------------------------------------------------------------------------
resource "aws_instance" "control_plane" {
  ami           = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type = var.control_plane_instance_type
  subnet_id     = var.subnet_ids[0]
  key_name      = aws_key_pair.cluster.key_name

  vpc_security_group_ids = [var.control_plane_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.control_plane.name

  user_data                   = local.control_plane_user_data
  user_data_replace_on_change = true

  root_block_device {
    volume_size           = var.control_plane_disk_gb
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    # IMDSv2 only. IMDSv1 is reachable by any process that can make an HTTP
    # request, including a compromised pod, which turns SSRF into credential
    # theft.
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-control-plane"
    Role = "control-plane"
  })
}

# ---------------------------------------------------------------------------
# Worker instances
# ---------------------------------------------------------------------------
resource "aws_instance" "worker" {
  count = var.worker_count

  ami           = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type = var.worker_instance_type
  # Spread across availability zones, which is what makes podAntiAffinity and
  # PodDisruptionBudgets meaningful rather than decorative.
  subnet_id = var.subnet_ids[count.index % length(var.subnet_ids)]
  key_name  = aws_key_pair.cluster.key_name

  vpc_security_group_ids = [var.worker_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.worker.name

  user_data                   = local.worker_user_data
  user_data_replace_on_change = true

  # Spot for workers. If a worker is reclaimed the cluster survives — pods
  # reschedule onto the remaining nodes. The control plane stays on-demand
  # because losing it means rebuilding the cluster.
  dynamic "instance_market_options" {
    for_each = var.use_spot_workers ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        spot_instance_type = "one-time"
      }
    }
  }

  root_block_device {
    volume_size           = var.worker_disk_gb
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-worker-${count.index}"
    Role = "worker"
  })

  # Not strictly required — workers poll SSM and would wait regardless — but it
  # makes the dependency explicit in the graph and keeps plan output honest.
  depends_on = [aws_instance.control_plane]
}
