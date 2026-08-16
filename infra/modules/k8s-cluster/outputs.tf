output "control_plane_public_ip" {
  description = "Public IP of the control plane. Use for SSH and kubectl."
  value       = aws_instance.control_plane.public_ip
}

output "control_plane_private_ip" {
  description = "Private IP of the control plane."
  value       = aws_instance.control_plane.private_ip
}

output "worker_public_ips" {
  description = "Public IPs of the worker nodes."
  value       = aws_instance.worker[*].public_ip
}

output "worker_private_ips" {
  description = "Private IPs of the worker nodes."
  value       = aws_instance.worker[*].private_ip
}

output "ssm_join_parameter" {
  description = "SSM parameter holding the kubeadm join command."
  value       = local.ssm_join_param
}

output "ssh_command" {
  description = "Ready-to-run SSH command for the control plane."
  value       = "ssh -i ~/.ssh/pulsedesk ubuntu@${aws_instance.control_plane.public_ip}"
}

output "kubeconfig_fetch_command" {
  description = "Copies the admin kubeconfig locally and rewrites the server address to the public IP."
  value = join(" && ", [
    "ssh -i ~/.ssh/pulsedesk ubuntu@${aws_instance.control_plane.public_ip} 'sudo cat /etc/kubernetes/admin.conf' > ~/.kube/pulsedesk-config",
    "sed -i 's|server: https://.*:6443|server: https://${aws_instance.control_plane.public_ip}:6443|' ~/.kube/pulsedesk-config",
    "export KUBECONFIG=~/.kube/pulsedesk-config"
    
  ])
}
output "worker_iam_role_name" {
  description = "IAM role used by Kubernetes worker nodes."
  value       = aws_iam_role.worker.name
}