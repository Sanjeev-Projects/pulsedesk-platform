##############################################################################
# VPC
#
# Public subnets only, no NAT gateway.
#
# A NAT gateway costs roughly £32/month plus data charges — by far the largest
# line item in a cluster this size, and more than the instances themselves.
# For a learning cluster the trade-off is worth making explicitly: nodes sit in
# public subnets with public IPs, and access is controlled by tightly scoped
# security groups rather than by network topology.
#
# For production the answer is different: nodes belong in private subnets with
# a NAT gateway for egress, and only the load balancer is public. The module is
# structured so adding private subnets later is an addition, not a rewrite.
##############################################################################

data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "main" {
  cidr_block = var.vpc_cidr

  # Both required for nodes to resolve each other by internal DNS name, which
  # kubeadm relies on.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-vpc"
  })
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-igw"
  })
}

# Two subnets across two availability zones. A single AZ would be cheaper in
# data transfer, but spreading nodes is what makes podAntiAffinity and
# PodDisruptionBudgets meaningful later.
resource "aws_subnet" "public" {
  count = var.subnet_count

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-public-${count.index}"
    # Required if an AWS load balancer controller is added later: it discovers
    # subnets by these tags rather than by configuration.
    "kubernetes.io/role/elb" = "1"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-public-rt"
  })
}

resource "aws_route_table_association" "public" {
  count = var.subnet_count

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
