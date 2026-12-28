output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = module.eks.cluster_name
}

output "app_settings" {
  description = "Settings published to SSM for the application deploy (no secrets)"
  value       = local.app_settings
}

output "kubeconfig_command" {
  description = "Command that connects kubectl to the cluster"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}
