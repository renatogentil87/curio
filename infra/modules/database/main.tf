terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}
/**
1. create db_subnet_group
2. create security_group (+ ingress rule from app SG)
3. (optional) create cluster_parameter_group
4. create rds_cluster          ← the "database", with serverlessv2 scaling block
5. create rds_cluster_instance ← db.serverless compute (1 for dev, 2 for Multi-AZ)
/**

 */

resource "aws_db_subnet_group" "this" {
  name       = "${var.environment}-aurora"
  subnet_ids = var.private_subnet_ids
}


resource "aws_rds_cluster" "this" {
  cluster_identifier = "${var.environment}-curio"
  engine = "aurora-postgresql"
  engine_mode = "provisioned"
  database_name = "curio"
  master_username = "admin_curio"

  manage_master_user_password = true
  db_subnet_group_name = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.aurora.id]
  storage_encrypted = true

  serverlessv2_scaling_configuration {
    max_capacity = 2
    min_capacity = 0.5
  }

  lifecycle {
    prevent_destroy = true
  }
  tags = {
    "Environment": "${var.environment}"
    "Name": "curios-dev"
    "ManagedBy": "Terraform"
  }
}

resource "aws_rds_cluster_instance" "cluster_instances" {
  count = 1
  identifier = "${var.environment}-curio-${count.index}"
  cluster_identifier = aws_rds_cluster.this.id
  instance_class = "db.serverless"
  engine = aws_rds_cluster.this.engine
}

resource "aws_security_group" "aurora" {
  name        = "${var.environment}-curio-aurora"
  description = "Aurora PostgreSQL access"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.environment}-curio-aurora" }
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  for_each                     = toset(var.allowed_security_group_ids)
  security_group_id            = aws_security_group.aurora.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL from allowed SG"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.aurora.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
  description       = "All outbound"
}


