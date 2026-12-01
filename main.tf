terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

# ------------------------------------------------------------------------------
# 1. AWS Provider and Universal Default Tagging
# ------------------------------------------------------------------------------
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      course         = "cloud-architectures"
      implementation = "terraform"
      task           = "complex-system-iac"
      responsible    = "nlholm"
      deployment     = var.environment
    }
  }
}

# Resource Group to aggregate all assets belonging to this project
resource "aws_resourcegroups_group" "complex_system" {
  name        = "${var.environment}-rg-complex-system"
  description = "Tracking all cloud resources provisioned for the Complex System project"

  resource_query {
    query = jsonencode({
      ResourceTypeFilters = ["AWS::AllSupported"]
      TagFilters = [
        {
          Key    = "task"
          Values = ["complex-system-iac"]
        },
        {
          Key    = "deployment"
          Values = [var.environment]
        }
      ]
    })
  }
}

# ------------------------------------------------------------------------------
# 2. Networking Tier: VPC, IGW, Subnets & Routing
# ------------------------------------------------------------------------------

# Main Virtual Private Cloud (VPC)
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.environment}-vpc-main"
  }
}

# Internet Gateway providing public connectivity
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.environment}-igw-main"
  }
}

# Single Public Subnet in AZ-a (Streamlined architecture for single EC2 host)
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = "${var.aws_region}a"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.environment}-subnet-public"
  }
}

# Private Subnets across two AZs (Strict requirement for AWS RDS Subnet Group)
resource "aws_subnet" "private_az1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_az1_cidr
  availability_zone = "${var.aws_region}a"

  tags = {
    Name = "${var.environment}-subnet-private-az1"
  }
}

resource "aws_subnet" "private_az2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_az2_cidr
  availability_zone = "${var.aws_region}b"

  tags = {
    Name = "${var.environment}-subnet-private-az2"
  }
}

# Public Route Table routing all outbound traffic (0.0.0.0/0) through IGW
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "${var.environment}-rt-public"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Isolated Private Route Table (No NAT Gateway; completely secures RDS backend)
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.environment}-rt-private"
  }
}

resource "aws_route_table_association" "private_az1" {
  subnet_id      = aws_subnet.private_az1.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_az2" {
  subnet_id      = aws_subnet.private_az2.id
  route_table_id = aws_route_table.private.id
}

# ------------------------------------------------------------------------------
# 3. Security Groups (Tiered Isolation)
# ------------------------------------------------------------------------------

# Public Compute Security Group (Web and Application Tier)
resource "aws_security_group" "web_app_sg" {
  name        = "${var.environment}-sg-web-app"
  description = "Allow inbound SSH, HTTP, and HTTPS from Internet"
  vpc_id      = aws_vpc.main.id

  dynamic "ingress" {
    for_each = [22, 80, 443]
    content {
      description = "Allow inbound TCP port ${ingress.value} from Internet"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.environment}-sg-web-app"
  }
}

# Private Database Security Group (Data Tier)
resource "aws_security_group" "db_sg" {
  name        = "${var.environment}-sg-rds-postgres"
  description = "Allow inbound PostgreSQL access exclusively from Web/App SG"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Inbound PostgreSQL access from Web/App EC2"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.web_app_sg.id]
  }

  egress {
    description = "Allow outbound traffic within VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.environment}-sg-rds-postgres"
  }
}

# ------------------------------------------------------------------------------
# 4. Data Tier: Dynamic Secure Passwords & Amazon RDS PostgreSQL
# ------------------------------------------------------------------------------

# Cryptographically strong random password for RDS PostgreSQL
resource "random_password" "db_password" {
  length  = 16
  special = false
}

# Cryptographically strong random password for Taiga Web Django Superuser
resource "random_password" "admin_password" {
  length  = 16
  special = false
}

# DB Subnet Group across two private subnets
resource "aws_db_subnet_group" "rds_subnet_group" {
  name        = "${var.environment}-rds-subnet-group"
  description = "Subnet group for RDS PostgreSQL across multiple AZs"
  subnet_ids  = [aws_subnet.private_az1.id, aws_subnet.private_az2.id]

  tags = {
    Name = "${var.environment}-rds-subnet-group"
  }
}

# Managed RDS PostgreSQL Instance (Single-AZ, cost-effective for demo)
resource "aws_db_instance" "postgres" {
  identifier             = "${var.environment}-taiga-postgres"
  allocated_storage      = 20
  max_allocated_storage  = 20
  storage_type           = "gp3"
  engine                 = "postgres"
  engine_version         = "16"
  instance_class         = "db.t3.micro"
  db_name                = var.db_name
  username               = var.db_username
  password               = random_password.db_password.result
  db_subnet_group_name   = aws_db_subnet_group.rds_subnet_group.name
  vpc_security_group_ids = [aws_security_group.db_sg.id]

  publicly_accessible = false
  skip_final_snapshot = true

  # Critical for AWS Learner Lab: Disable Enhanced Monitoring to prevent IAM role failures
  monitoring_interval = 0

  tags = {
    Name = "${var.environment}-rds-postgres"
  }
}

# ------------------------------------------------------------------------------
# 5. Compute Tier: EC2 Instance, Key Pair, EIP & Dynamic Bootstrap
# ------------------------------------------------------------------------------

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_key_pair" "vm_key" {
  key_name   = "${var.environment}-vm-keypair"
  public_key = file(pathexpand(var.public_key_path))
}

# Elastic IP for predictable nip.io domain mapping
resource "aws_eip" "taiga_eip" {
  domain     = "vpc"
  depends_on = [aws_internet_gateway.igw]

  tags = {
    Name = "${var.environment}-eip-taiga"
  }
}

# Compute Instance hosting Reverse Proxy & Docker Containers
resource "aws_instance" "taiga_server" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.web_app_sg.id]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.vm_key.key_name

  iam_instance_profile = "LabInstanceProfile"

  root_block_device {
    volume_size           = 25
    volume_type           = "gp3"
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "optional"
    http_put_response_hop_limit = 1
  }

  # Dynamic User Data Script passing RDS credentials, EIP, and admin password
  user_data = templatefile("${path.module}/bootstrap.sh", {
    db_host        = aws_db_instance.postgres.address
    db_name        = var.db_name
    db_user        = var.db_username
    db_password    = random_password.db_password.result
    elastic_ip     = aws_eip.taiga_eip.public_ip
    admin_password = random_password.admin_password.result
  })

  user_data_replace_on_change = true

  tags = {
    Name = "${var.environment}-vm-taiga-server"
  }

  depends_on = [aws_db_instance.postgres]
}

resource "aws_eip_association" "taiga_eip_assoc" {
  instance_id   = aws_instance.taiga_server.id
  allocation_id = aws_eip.taiga_eip.id
}
