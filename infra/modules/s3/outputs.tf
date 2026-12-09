output "bucket_name" {
  description = "bucket name"
  value       = aws_s3_bucket.curio-videos.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.curio-videos.arn
}