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

output "hosted_zone_id" {
  description = "Route53 zone ID of the store domain"
  value       = aws_route53_zone.main.zone_id
}

output "certificate_arn" {
  description = "ACM certificate used by the load balancer"
  value       = aws_acm_certificate_validation.app.certificate_arn
}

output "hosted_zone_name_servers" {
  description = "Name servers to enter as NS records in the parent domain"
  value       = aws_route53_zone.main.name_servers
}

# Stored as GitHub variables, not secrets: an ARN is not a credential
output "github_role_arns" {
  description = "Values of the GitHub variables AWS_ROLE_*"
  value = {
    AWS_ROLE_ECR_PUSH = aws_iam_role.ecr_push.arn
    AWS_ROLE_TF_PLAN  = aws_iam_role.tf_plan.arn
    AWS_ROLE_TF_APPLY = aws_iam_role.tf_apply.arn
    AWS_ROLE_DEPLOY   = aws_iam_role.deploy.arn
  }
}
