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

variable "vpc_cidr" {
  description = "Address range of the VPC, split into private and public subnets in vpc.tf"
  type        = string
  default     = "10.20.0.0/16"
}
