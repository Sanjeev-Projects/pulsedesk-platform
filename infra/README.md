# Infrastructure

Terraform for a self-managed Kubernetes cluster on EC2: one control plane and
two workers, bootstrapped with kubeadm.

## Layout

```
infra/
├── bootstrap/              S3 + DynamoDB for remote state (run once)
├── modules/
│   ├── vpc/                VPC, public subnets, IGW, routing
│   ├── security-groups/    Per-role groups with kubeadm's port requirements
│   └── k8s-cluster/        IAM, key pair, instances, kubeadm user-data
└── environments/
    └── dev/                Wiring and configuration
```

## Prerequisites

```bash
# SSH key
ssh-keygen -t ed25519 -f ~/.ssh/pulsedesk -C "pulsedesk-cluster"

# Your public IP
curl -s https://checkip.amazonaws.com

# AWS credentials — an IAM user, never root
aws sts get-caller-identity
```

Set a billing alarm before the first apply.

## Order of operations

```bash
# 1. State backend, once
cd bootstrap
terraform init && terraform apply
# copy the backend_config output

# 2. Uncomment and fill in environments/dev/backend.tf, then:
cd ../environments/dev
cp terraform.tfvars.example terraform.tfvars   # edit it
terraform init
terraform plan
terraform apply
```

Apply returns in about two minutes. **kubeadm keeps running for another five to
ten.** Follow the `next_steps` output.

## Architecture notes

**Public subnets, no NAT gateway.** A NAT gateway is ~£32/month plus data —
more than the instances. Nodes sit in public subnets with tightly scoped
security groups instead. For production, nodes belong in private subnets with
only the load balancer public.

**Worker registration via SSM Parameter Store.** The control plane publishes the
join command as a SecureString; workers poll for it with a read-only IAM policy
scoped to that single parameter. The alternatives are worse: a pre-shared token
in user-data is visible in instance metadata and Terraform state, SSH between
nodes needs key distribution, and manual copy-paste breaks automation.

**Spot workers, on-demand control plane.** A reclaimed worker causes pods to
reschedule. A reclaimed control plane means rebuilding the cluster.

**IMDSv2 required.** IMDSv1 is reachable by any process that can make an HTTP
request, including a compromised pod, which turns an SSRF bug into credential
theft.

**Flannel, pinned pod CIDR.** Flannel's published manifest expects
10.244.0.0/16. Changing `pod_cidr` without patching that manifest produces pods
with addresses the overlay cannot route.

**Instance sizing.** kubeadm's preflight check requires 2 vCPUs and fails below
that, so the control plane cannot be smaller than t3.medium in practice. Adding
Prometheus, Grafana, Loki and ArgoCD later will need more worker memory —
expect to move one worker to t3.medium.

## Cost

Spot workers, on-demand control plane, in eu-west-2:

| Resource | Rate |
|---|---|
| t3.medium control plane | ~$0.048/hr |
| 2 × t3.small spot | ~$0.012/hr |
| EBS (70GB gp3) | ~$0.008/hr |
| **Total** | **~$0.07/hr** |

A six-hour session is about $0.40. **Destroy between sessions.**

## Teardown

```bash
terraform destroy
```

Then verify nothing was orphaned — this is where surprise bills come from:

```bash
aws ec2 describe-instances --region eu-west-2 \
  --filters "Name=tag:Project,Values=pulsedesk" \
            "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].InstanceId'

aws ec2 describe-volumes --region eu-west-2 \
  --filters "Name=status,Values=available" \
  --query 'Volumes[].VolumeId'

aws elbv2 describe-load-balancers --region eu-west-2 \
  --query 'LoadBalancers[].LoadBalancerName'
```

Load balancers created by Kubernetes Services are not tracked by Terraform and
survive `destroy`. Delete any Kubernetes Services of type LoadBalancer before
tearing down.

## Troubleshooting

**Nodes stuck NotReady** — CNI is missing or failed.
`kubectl get pods -n kube-flannel`

**Workers never join** — check the worker log and confirm the join command
reached SSM.
```bash
ssh ubuntu@<worker-ip> 'sudo tail -50 /var/log/k8s-bootstrap.log'
aws ssm get-parameter --name /pulsedesk/kubeadm/join-command --with-decryption
```

**kubectl TLS error about the certificate** — the public IP is not in the
certificate SANs. It is added at init time, so this means the IP changed; the
cluster must be rebuilt or the certificate regenerated.

**Join token expired** — tokens last 24 hours.
```bash
ssh ubuntu@<control-plane-ip> 'sudo kubeadm token create --print-join-command'
```

**Pods on different nodes cannot reach each other** — Flannel VXLAN (UDP 8472)
is blocked. Check the security group rules; this presents as a DNS failure and
is not one.
