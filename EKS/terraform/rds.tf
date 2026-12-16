# Replaces the in-cluster PostgreSQL of the other labs. Vault logs in as the
# master user to create and revoke the dynamic roles; the application only
# ever logs in with those roles. The instance is private to the VPC.

resource "random_password" "postgres_admin" {
  length  = 32
  special = false
}

resource "aws_security_group" "postgres" {
  name_prefix = "${var.cluster_name}-postgres-"
  description = "PostgreSQL from the ${var.cluster_name} node subnets"
  vpc_id      = module.vpc.vpc_id

  lifecycle {
    create_before_destroy = true
  }
}

# Vault, the application, and the seed job run as pods on the private subnets.
resource "aws_vpc_security_group_ingress_rule" "postgres" {
  for_each = toset(module.vpc.private_subnets_cidr_blocks)

  security_group_id = aws_security_group.postgres.id
  description       = "PostgreSQL from ${each.value}"
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
  cidr_ipv4         = each.value
}

resource "aws_db_instance" "postgres" {
  identifier     = "${var.cluster_name}-postgres"
  engine         = "postgres"
  engine_version = var.postgres_engine_version
  instance_class = var.postgres_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.postgres_database
  username = var.postgres_admin_username
  password = random_password.postgres_admin.result
  port     = 5432

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.postgres.id]
  publicly_accessible    = false

  # Laboratory: no backups, nothing kept on destroy.
  backup_retention_period    = 0
  skip_final_snapshot        = true
  deletion_protection        = false
  apply_immediately          = true
  auto_minor_version_upgrade = true
}
