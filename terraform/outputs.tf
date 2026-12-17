output "bucket_name" {
  value = aws_s3_bucket.digests.id
}

output "lambda_name" {
  value = aws_lambda_function.digest.function_name
}

output "log_group" {
  value = aws_cloudwatch_log_group.lambda.name
}
