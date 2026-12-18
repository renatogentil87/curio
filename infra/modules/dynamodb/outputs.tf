output "catalog_table_name" {
  value = aws_dynamodb_table.course_catalog.name
}

output "catalog_table_arn" {
  value = aws_dynamodb_table.course_catalog.arn
}
output "progress_table_name" {
  value = aws_dynamodb_table.user_progress.name
}
