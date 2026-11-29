terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}
<<<<<<< HEAD
/**
1. create db_subnet_group
2. create security_group (+ ingress rule from app SG)
3. (optional) create cluster_parameter_group
4. create rds_cluster          ← the "database", with serverlessv2 scaling block
5. create rds_cluster_instance ← db.serverless compute (1 for dev, 2 for Multi-AZ)
/**

 */
cd ~/shared/tam-work/projects/shopflow

resource "aws_db_subnet_group" "this" {
  name       = "${var.environment}-aurora"
  subnet_ids = var.private_subnet_ids   # the whole list, directly
}
=======
>>>>>>> origin/main
