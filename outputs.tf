output "vpc_id" {
  description = "VPC Identifier"
  value       = aws_vpc.main.id
}

output "resource_group_arn" {
  description = "ARN of the AWS Resource Group"
  value       = aws_resourcegroups_group.complex_system.arn
}

output "rds_address" {
  description = "Host address of the PostgreSQL RDS instance"
  value       = aws_db_instance.postgres.address
}

output "taiga_elastic_ip" {
  description = "Static Elastic IP assigned to the Taiga EC2 server"
  value       = aws_eip.taiga_eip.public_ip
}

output "taiga_http_url" {
  description = "Fallback public HTTP URL for accessing Taiga if Let's Encrypt rate-limits nip.io"
  value       = "http://${aws_eip.taiga_eip.public_ip}.nip.io"
}

output "taiga_https_url" {
  description = "Public HTTPS URL for accessing Taiga via nip.io dummy domain"
  value       = "https://${aws_eip.taiga_eip.public_ip}.nip.io"
}

output "taiga_admin_username" {
  description = "Initial Superuser username for Taiga web interface"
  value       = "admin"
}

output "taiga_admin_password" {
  description = "Auto-generated initial Superuser password for Taiga web interface"
  value       = random_password.admin_password.result
  sensitive   = true
}

output "taiga_admin_password_command" {
  description = "Helper command to read the generated admin password in plain text"
  value       = "terraform output -raw taiga_admin_password"
}

output "ssh_connection_command" {
  description = "Direct SSH terminal command to connect to the Taiga EC2 host"
  value       = "ssh -i ~/.ssh/vm-keypair ubuntu@${aws_eip.taiga_eip.public_ip}"
}

output "deployment_next_steps" {
  description = "Post-deployment operational reminder for the demo"
  value       = "IMPORTANT: Wait 3-4 minutes after apply completes for EC2 cloud-init to finish pulling Docker images and running database migrations before opening taiga_https_url (or taiga_http_url if Certbot was rate-limited)."
}
