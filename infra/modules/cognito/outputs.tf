output "cognito_user_pool" {
  value = aws_cognito_user_pool.curio_pool.arn
}

output "client_id" {
  value = aws_cognito_user_pool_client.curio-client.id
}

output "cognito_domain" {
  value = aws_cognito_user_pool_domain.curio-domain.domain
}
