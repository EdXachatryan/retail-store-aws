# Permissions boundary for every IAM role the platform stack creates.
#
# A boundary gives no permissions. It is a ceiling: a role can do only what its
# own policies allow AND what the boundary allows. The apply role may create
# roles only with this boundary (see github-oidc.tf), so even a role with
# AdministratorAccess attached could do no more than what is listed here.
#
# The name starts with "gha-", not with "<project>-", so the apply role cannot
# change this policy. If the platform needs a new AWS service in a role, add it
# here and apply the bootstrap stack by hand first.

data "aws_iam_policy_document" "boundary" {
  # EKS cluster role: nodes, disks, network and load balancers. What it really
  # gets is much narrower and comes from the AmazonEKS* managed policies.
  statement {
    sid = "EksAutoMode"
    actions = [
      "acm:DescribeCertificate",
      "acm:ListCertificates",
      "autoscaling:*",
      "cognito-idp:DescribeUserPoolClient",
      "ec2:*",
      "elasticloadbalancing:*",
      "kms:DescribeKey",
      "shield:CreateProtection",
      "shield:DeleteProtection",
      "shield:DescribeProtection",
      "shield:GetSubscriptionState",
      "shield:TagResource",
      "wafv2:AssociateWebACL",
      "wafv2:DisassociateWebACL",
      "wafv2:GetWebACL",
      "wafv2:GetWebACLForResource",
      "wafv2:ListWebACLs",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "EksNodeInstanceProfile"
    actions   = ["iam:AddRoleToInstanceProfile"]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/eks*"]
  }

  statement {
    sid       = "PassNodeRoleToEc2"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.project}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/aws-service-role/*"]
  }

  # EKS node role: pull images, hand Pod Identity credentials to pods
  statement {
    sid = "EksNodes"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:BatchImportUpstreamImage",
      "ecr:GetAuthorizationToken",
      "ecr:GetDownloadUrlForLayer",
      "eks-auth:AssumeRoleForPodIdentity",
    ]
    resources = ["*"]
  }

  # Pod roles (carts, orders): only this project's tables and queues
  statement {
    sid     = "ProjectData"
    actions = ["dynamodb:*", "sqs:*"]
    resources = [
      "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${var.project}-*",
      "arn:aws:sqs:${var.region}:${local.account_id}:${var.project}-*",
    ]
  }
}

resource "aws_iam_policy" "boundary" {
  name        = "gha-${var.project}-boundary"
  description = "Upper limit for all IAM roles created by the platform pipeline"
  policy      = data.aws_iam_policy_document.boundary.json
}
