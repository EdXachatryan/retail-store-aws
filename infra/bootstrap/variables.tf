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

variable "services" {
  description = "Application services that get an ECR repository"
  type        = list(string)
  default     = ["ui", "catalog", "cart", "checkout", "orders"]
}
