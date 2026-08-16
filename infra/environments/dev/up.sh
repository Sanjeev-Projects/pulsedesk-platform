# #!/usr/bin/env bash
# set -euo pipefail
# cd "$(dirname "$0")"

# echo "→ Refreshing admin IP"
# NEWIP=$(curl -s https://checkip.amazonaws.com)
# sed -i "s|^admin_cidrs.*|admin_cidrs = [\"$NEWIP/32\"]|" terraform.tfvars
# echo "  $NEWIP"

# echo "→ terraform apply"
# terraform apply -auto-approve

# CP=$(terraform output -raw control_plane_public_ip)
# echo "→ Control plane: $CP"
# ssh-keygen -R "$CP" 2>/dev/null || true

# echo "→ Waiting for bootstrap (5-10 min)"
# until ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 \
#       -i ~/.ssh/pulsedesk ubuntu@"$CP" \
#       'test -f /var/lib/k8s-bootstrap-complete' 2>/dev/null; do
#   printf '.'
#   sleep 20
# done
# echo " ready"

# echo "→ Fetching kubeconfig"
# mkdir -p ~/.kube
# ssh -o StrictHostKeyChecking=no -i ~/.ssh/pulsedesk ubuntu@"$CP" \
#   'sudo cat /etc/kubernetes/admin.conf' > ~/.kube/pulsedesk-config
# sed -i "s|server: https://.*:6443|server: https://$CP:6443|" ~/.kube/pulsedesk-config

# export KUBECONFIG=~/.kube/pulsedesk-config
# kubectl get nodes -o wide

# echo
# echo "Run: export KUBECONFIG=~/.kube/pulsedesk-config"
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

echo "→ Refreshing admin IP"
NEWIP=$(curl -s https://checkip.amazonaws.com)
sed -i "s|^admin_cidrs.*|admin_cidrs = [\"$NEWIP/32\"]|" terraform.tfvars
echo "  $NEWIP"

echo "→ Step 1: Provisioning base infrastructure (VPC, SGs, EC2 cluster)"
terraform apply \
  -target=module.vpc \
  -target=module.security_groups \
  -target=module.cluster \
  -auto-approve

CP=$(terraform output -raw control_plane_public_ip)
echo "→ Control plane IP: $CP"
ssh-keygen -R "$CP" 2>/dev/null || true

echo "→ Step 2: Waiting for k8s bootstrap on control plane (5-10 min)"
until ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 \
      -i ~/.ssh/pulsedesk ubuntu@"$CP" \
      'test -f /var/lib/k8s-bootstrap-complete' 2>/dev/null; do
  printf '.'
  sleep 20
done
echo " ready"

echo "→ Step 3: Fetching kubeconfig"
mkdir -p ~/.kube
ssh -o StrictHostKeyChecking=no -i ~/.ssh/pulsedesk ubuntu@"$CP" \
  'sudo cat /etc/kubernetes/admin.conf' > ~/.kube/pulsedesk-config
sed -i "s|server: https://.*:6443|server: https://$CP:6443|" ~/.kube/pulsedesk-config

export KUBECONFIG=~/.kube/pulsedesk-config
kubectl get nodes -o wide

echo "→ Step 4: Auto-patching node providerIDs for AWS ALB Controller"
for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  ip=$(kubectl get node "$node" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
  read -r az id <<< "$(aws ec2 describe-instances --region eu-west-2 --filters "Name=private-ip-address,Values=$ip" --query "Reservations[0].Instances[0].[Placement.AvailabilityZone,InstanceId]" --output text)"
  if [ -n "$id" ] && [ "$id" != "None" ]; then
    echo "  Patching $node -> aws:///$az/$id"
    kubectl patch node "$node" -p "{\"spec\":{\"providerID\":\"aws:///$az/$id\"}}"
  fi
done

echo "→ Step 5: Applying remaining Terraform resources (Helm & Ingress)"
terraform apply -auto-approve

echo
echo "✓ Cluster & Load Balancer fully provisioned!"
echo "Run: export KUBECONFIG=~/.kube/pulsedesk-config"