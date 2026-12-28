variable "region" {
  description = "AWS region of the platform"
  type        = string
  default     = "eu-central-1"
}

variable "project" {
  description = "Name prefix. Every IAM role created here must start with it (the CI apply role may manage only <project>-* IAM objects)."
  type        = string
  default     = "retail-edik"
}

variable "kubernetes_version" {
  description = "EKS version. Keep it in standard support (1.36: until 2 August 2027); after that the control plane costs $0.60/h instead of $0.10/h."
  type        = string
  default     = "1.36"
}

variable "vpc_cidr" {
  description = "Address range of the VPC, split into private and public subnets in vpc.tf"
  type        = string
  default     = "10.20.0.0/16"
}

variable "app_namespace" {
  description = "Kubernetes namespace of the application"
  type        = string
  default     = "retail"
}

variable "admin_principal_arns" {
  description = "IAM users or roles of humans who get cluster-admin in EKS (the user must already exist in the account)"
  type        = list(string)
  default     = ["arn:aws:iam::941455296646:user/edik-admin"]
}
