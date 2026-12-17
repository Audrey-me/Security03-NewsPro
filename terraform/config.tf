# the IAM resource
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${var.project}-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

locals {
  # us.amazon.nova-2-lite-v1:0 -> amazon.nova-2-lite-v1:0
  nova_base_model_id = join(".", slice(split(".", var.nova_model_id), 1, length(split(".", var.nova_model_id))))
}

data "aws_iam_policy_document" "lambda" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda.arn}:*"]
  }

  statement {
    sid       = "ReadApiKeys"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [aws_ssm_parameter.elevenlabs.arn]
  }

  statement {
    sid       = "ReadWriteDigests"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.digests.arn}/*"]
  }

  # Without this, a missing seen.json on the first run returns 403 instead of 404.
  statement {
    sid       = "ListDigests"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.digests.arn]
  }

  statement {
    sid       = "SendEmail"
    actions   = ["ses:SendEmail", "ses:SendRawEmail"]
    resources = [aws_sesv2_email_identity.me.arn, aws_sesv2_email_identity.domain.arn]
  }

  # The profile can route to any of its regions, so the model ARN needs a region wildcard.
  statement {
    sid     = "InvokeNova"
    actions = ["bedrock:InvokeModel"]
    resources = [
      "arn:aws:bedrock:${var.region}:${data.aws_caller_identity.current.account_id}:inference-profile/${var.nova_model_id}",
      "arn:aws:bedrock:*::foundation-model/${local.nova_base_model_id}",
    ]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "${var.project}-lambda"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda.json
}

# --- EventBridge Scheduler role ---

data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${var.project}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.digest.arn]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "${var.project}-scheduler"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler.json
}


# the eventbridge scheduler
resource "aws_scheduler_schedule" "daily" {
  name                         = "${var.project}-daily"
  schedule_expression          = "cron(0 7 * * ? *)"
  schedule_expression_timezone = "Europe/London"
  state                        = var.schedule_enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.digest.arn
    role_arn = aws_iam_role.scheduler.arn

    # Only covers failures to start the Lambda, not errors inside it.
    retry_policy {
      maximum_retry_attempts       = 2
      maximum_event_age_in_seconds = 3600
    }
  }
}

# the Lambda service

# Run ../build.sh first: it puts the code and its libraries in build/package.
data "archive_file" "lambda" {
  type        = "zip"
  source_dir  = "${path.module}/build/package"
  output_path = "${path.module}/build/lambda.zip"
  excludes    = ["__pycache__"]
}

resource "aws_lambda_function" "digest" {
  function_name    = "${var.project}-digest"
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "main.lambda_handler"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 300
  memory_size      = 512

  # Names only. The API keys are read from SSM at run time.
  environment {
    variables = {
      BUCKET_NAME          = aws_s3_bucket.digests.id
      EMAIL_TO   = var.my_email
      EMAIL_FROM = "digest@${var.sender_domain}"
      NOVA_MODEL_ID        = var.nova_model_id
      ELEVENLABS_KEY_PARAM = aws_ssm_parameter.elevenlabs.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy.lambda]
}

resource "aws_lambda_function_event_invoke_config" "digest" {
  function_name          = aws_lambda_function.digest.function_name
  maximum_retry_attempts = 0
}


# the S3 bucket service
resource "aws_s3_bucket" "digests" {
  bucket = "${var.project}-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "digests" {
  bucket                  = aws_s3_bucket.digests.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "digests" {
  bucket = aws_s3_bucket.digests.id

  rule {
    id     = "archive-digests"
    status = "Enabled"

    filter {
      prefix = "digests/"
    }

    # S3 skips files under 128 KB by default, so small .md files stay in Standard.
    transition {
      days          = 30
      storage_class = "GLACIER_IR"
    }
  }
}


# SES Service: AWS emails a confirmation link to this address. Click it before the first run.
resource "aws_sesv2_email_identity" "me" {
  email_identity = var.my_email
}
resource "aws_sesv2_email_identity" "domain" {
  email_identity = var.sender_domain
}

data "aws_route53_zone" "domain" {
  name = var.sender_domain
}

# Proves to mail providers that SES may send for this domain. SES always gives 3 tokens.
resource "aws_route53_record" "dkim" {
  count   = 3
  zone_id = data.aws_route53_zone.domain.zone_id
  name    = "${aws_sesv2_email_identity.domain.dkim_signing_attributes[0].tokens[count.index]}._domainkey.${var.sender_domain}"
  type    = "CNAME"
  ttl     = 300
  records = ["${aws_sesv2_email_identity.domain.dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}

# Cloudwatch service
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${var.project}-digest"
  retention_in_days = 30
}

# No SNS, so this shows in the CloudWatch console but sends no notification.
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "${var.project}-digest-errors"
  alarm_description   = "The daily digest run failed."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.digest.function_name
  }
}

# value_wo is write-only, so the keys never reach the Terraform state.
resource "aws_ssm_parameter" "elevenlabs" {
  name             = "/${var.project}/elevenlabs-api-key"
  type             = "SecureString"
  value_wo         = var.elevenlabs_api_key
  value_wo_version = var.api_keys_version
}




