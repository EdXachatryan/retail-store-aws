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
