output "state_bucket" {
  description = "S3 bucket with the Terraform state of both stacks"
  value       = aws_s3_bucket.state.bucket
}

output "ecr_repositories" {
  description = "ECR repository URL of each service"
  value       = { for k, r in aws_ecr_repository.svc : k => r.repository_url }
}

output "ecr_registry" {
  description = "Value of the GitHub variable ECR_REGISTRY"
  value       = "${local.account_id}.dkr.ecr.${var.region}.amazonaws.com"
}
