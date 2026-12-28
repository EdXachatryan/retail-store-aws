variable "region" {
  description = "AWS region for everything in this project"
  type        = string
  default     = "eu-central-1"
}

variable "project" {
  description = "Name prefix for all resources. Platform IAM roles must start with it; CI may only manage IAM under this prefix."
  type        = string
  default     = "retail-edik"
}

variable "github_repo" {
  description = "owner/name of the GitHub repository allowed to assume the CI roles"
  type        = string
  default     = "EdXachatryan/retail-store-aws"
}

variable "github_owner_id" {
  description = "Immutable numeric ID of the repository owner (gh api users/<owner> -q .id)"
  type        = string
}

variable "github_repo_id" {
  description = "Immutable numeric ID of the repository (gh api repos/<owner>/<repo> -q .id)"
  type        = string
}

variable "domain" {
  description = "Domain of the store. A public Route53 zone with this name must already exist."
  type        = string
  default     = "edretail.c-loud.am"
}

variable "services" {
  description = "Application services that get an ECR repository"
  type        = list(string)
  default     = ["ui", "catalog", "cart", "checkout", "orders"]
}
