terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
provider "aws" {
  region = var.region
}
variable "region" {
  type    = string
  default = "ap-southeast-2"
}
variable "role_name" {
  type    = string
  default = "ceis-lab1-sagemaker-role"
}
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["sagemaker.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "sagemaker" {
  name               = var.role_name
  assume_role_policy = data.aws_iam_policy_document.trust.json
}
locals {
  policies = toset([
    "arn:aws:iam::aws:policy/AmazonS3FullAccess",
    "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess",
    "arn:aws:iam::aws:policy/CloudWatchLogsFullAccess",
  ])
}
resource "aws_iam_role_policy_attachment" "lab" {
  for_each   = local.policies
  role       = aws_iam_role.sagemaker.name
  policy_arn = each.value
}
output "role_arn" {
  value = aws_iam_role.sagemaker.arn
}
output "attached_policies" {
  value = keys(aws_iam_role_policy_attachment.lab)
}
