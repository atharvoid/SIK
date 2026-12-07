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
  default = "ceis-lab3-sagemaker-role"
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

data "aws_caller_identity" "current" {}
data "aws_sagemaker_prebuilt_ecr_image" "linear" {
  repository_name = "linear-learner"
}
resource "aws_s3_bucket" "data" {
  bucket_prefix = "ceis-lab3-"
  force_destroy = true
}
resource "aws_s3_object" "train" {
  bucket  = aws_s3_bucket.data.id
  key     = "train/train.csv"
  content = "30,500\n40,700\n50,900\n60,1100\n70,1300\n80,1500\n90,1700\n100,1900\n"
}
resource "aws_s3_object" "validation" {
  bucket  = aws_s3_bucket.data.id
  key     = "validation/validation.csv"
  content = "110,2100\n120,2300\n"
}
resource "aws_sagemaker_training_job" "lab" {
  training_job_name = "ceis-lab3-linear"
  role_arn          = aws_iam_role.sagemaker.arn
  algorithm_specification {
    training_image      = data.aws_sagemaker_prebuilt_ecr_image.linear.registry_path
    training_input_mode = "File"
  }
  hyper_parameters = {
    predictor_type  = "regressor"
    feature_dim     = "1"
    mini_batch_size = "4"
    epochs          = "20"
    loss            = "squared_loss"
  }
  input_data_config {
    channel_name = "train"
    content_type = "text/csv"
    data_source {
      s3_data_source {
        s3_data_type              = "S3Prefix"
        s3_uri                    = "s3://${aws_s3_bucket.data.id}/train/"
        s3_data_distribution_type = "FullyReplicated"
      }
    }
  }
  input_data_config {
    channel_name = "validation"
    content_type = "text/csv"
    data_source {
      s3_data_source {
        s3_data_type              = "S3Prefix"
        s3_uri                    = "s3://${aws_s3_bucket.data.id}/validation/"
        s3_data_distribution_type = "FullyReplicated"
      }
    }
  }
  output_data_config { s3_output_path = "s3://${aws_s3_bucket.data.id}/output/" }
  resource_config {
    instance_count    = 1
    instance_type     = "ml.g5.xlarge"
    volume_size_in_gb = 30
  }
  stopping_condition { max_runtime_in_seconds = 1800 }
  depends_on = [aws_iam_role_policy_attachment.lab, aws_s3_object.train, aws_s3_object.validation]
}
output "training_job_name" { value = aws_sagemaker_training_job.lab.training_job_name }
