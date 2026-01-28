output "cloudfront_domain" {
  value       = aws_cloudfront_distribution.todo.domain_name
  description = "The domain name of your CloudFront distribution (use this URL to access the app)"
}


