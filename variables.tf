# ==============================================================================
# AWS Provider & Environment Variables
# ==============================================================================

variable "aws_region" {
  description = "AWS deployment region"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment name"
  type        = string
  default     = "dev"
}

# ==============================================================================
# Network CIDR Configurations
# ==============================================================================

variable "vpc_cidr" {
  description = "CIDR block for the Virtual Private Cloud"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR block for the Public Subnet (Hosts EC2 & Nginx Reverse Proxy)"
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_az1_cidr" {
  description = "CIDR block for Private Subnet in AZ1 (Primary for RDS Subnet Group)"
  type        = string
  default     = "10.0.11.0/24"
}

variable "private_subnet_az2_cidr" {
  description = "CIDR block for Private Subnet in AZ2 (Secondary for RDS Subnet Group)"
  type        = string
  default     = "10.0.12.0/24"
}

# ==============================================================================
# Compute & Key Configuration
# ==============================================================================

variable "instance_type" {
  description = "EC2 instance size (t3.medium required for Taiga Celery workers)"
  type        = string
  default     = "t3.medium"
}

variable "public_key_path" {
  description = "Local path to the SSH public key"
  type        = string
  default     = "~/.ssh/vm-keypair.pub"
}

# ==============================================================================
# Database Configuration (Data Tier) - Dynamic Passwords Used
# ==============================================================================

variable "db_name" {
  description = "Database name inside RDS PostgreSQL"
  type        = string
  default     = "taiga"
}

variable "db_username" {
  description = "Master administrative username for RDS PostgreSQL"
  type        = string
  default     = "taiga"
}
