output "control_plane_public_ip" {
  description = "Public IP of the control plane."
  value       = module.cluster.control_plane_public_ip
}

output "worker_public_ips" {
  description = "Public IPs of the worker nodes."
  value       = module.cluster.worker_public_ips
}

output "ssh_command" {
  description = "SSH into the control plane."
  value       = module.cluster.ssh_command
}

output "kubeconfig_fetch_command" {
  description = "Fetch the kubeconfig and point it at the public IP."
  value       = module.cluster.kubeconfig_fetch_command
}

output "next_steps" {
  description = "What to do after apply completes."
  value       = <<-EOT

    Bootstrap takes 5-10 minutes after apply returns. The instances exist
    immediately; kubeadm is still running.

    1. Watch the control plane finish:
         ssh -i ~/.ssh/pulsedesk ubuntu@${module.cluster.control_plane_public_ip} \
           'sudo tail -f /var/log/k8s-bootstrap.log'

       Wait for "Control plane ready".

    2. Fetch the kubeconfig:
         mkdir -p ~/.kube
         ssh -i ~/.ssh/pulsedesk ubuntu@${module.cluster.control_plane_public_ip} \
           'sudo cat /etc/kubernetes/admin.conf' > ~/.kube/pulsedesk-config
         sed -i 's|server: https://.*:6443|server: https://${module.cluster.control_plane_public_ip}:6443|' \
           ~/.kube/pulsedesk-config
         export KUBECONFIG=~/.kube/pulsedesk-config

    3. Confirm all three nodes are Ready:
         kubectl get nodes -o wide

       Workers poll SSM for the join command, so they appear a few minutes
       after the control plane. If a worker never joins, check its log:
         ssh -i ~/.ssh/pulsedesk ubuntu@<worker-ip> \
           'sudo tail -50 /var/log/k8s-bootstrap.log'

    4. When finished for the session:
         terraform destroy

       Then confirm nothing was orphaned:
         aws ec2 describe-instances --region ${var.aws_region} \
           --filters "Name=tag:Project,Values=pulsedesk" \
           "Name=instance-state-name,Values=running" \
           --query 'Reservations[].Instances[].InstanceId'

  EOT
}
