terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}
provider "aws" { region = var.region }
variable "region" { default = "ap-southeast-2" }
variable "selected_labs" { default = "2 3 4 5" }
variable "prefix" { default = "ceis-notebook-labs" }
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["sagemaker.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "role" {
  name               = "${var.prefix}-role"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}
resource "aws_iam_role_policy_attachment" "sm" {
  role       = aws_iam_role.role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess"
}
resource "aws_iam_role_policy" "s3" {
  role = aws_iam_role.role.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["s3:ListBucket"], Resource = aws_s3_bucket.lab.arn },
    { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject"], Resource = "${aws_s3_bucket.lab.arn}/*" },
    { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "*" }
  ] })
}
resource "aws_s3_bucket" "lab" {
  bucket_prefix = "ceis-notebook-labs-"
  force_destroy = true
}
resource "aws_s3_object" "scripts" {
  for_each = fileset("${path.module}/scripts", "*.py")
  bucket   = aws_s3_bucket.lab.id
  key      = "scripts/${each.value}"
  source   = "${path.module}/scripts/${each.value}"
  etag     = filemd5("${path.module}/scripts/${each.value}")
}
resource "aws_sagemaker_notebook_instance_lifecycle_configuration" "run" {
  name     = "${var.prefix}-lifecycle"
  on_start = base64encode(templatefile("${path.module}/bootstrap.sh.tftpl", { bucket = aws_s3_bucket.lab.id, region = var.region, labs = var.selected_labs }))
}
resource "aws_sagemaker_notebook_instance" "lab" {
  name                  = var.prefix
  role_arn              = aws_iam_role.role.arn
  instance_type         = "ml.t3.medium"
  lifecycle_config_name = aws_sagemaker_notebook_instance_lifecycle_configuration.run.name
  depends_on            = [aws_iam_role_policy_attachment.sm, aws_iam_role_policy.s3, aws_s3_object.scripts]
}
output "bucket" { value = aws_s3_bucket.lab.id }
output "notebook" { value = aws_sagemaker_notebook_instance.lab.name }
