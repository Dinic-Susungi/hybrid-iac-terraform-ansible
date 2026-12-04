output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "VPC CIDR block."
  value       = aws_vpc.this.cidr_block
}

output "private_subnet_ids" {
  description = "App-tier subnet IDs, in AZ order."
  value       = [for az in local.azs : aws_subnet.private[az].id]
}

output "private_subnet_cidrs" {
  description = "App-tier subnet CIDRs, in AZ order."
  value       = [for az in local.azs : aws_subnet.private[az].cidr_block]
}

output "data_subnet_ids" {
  description = "Data-tier subnet IDs, in AZ order."
  value       = [for az in local.azs : aws_subnet.data[az].id]
}

output "private_route_table_ids" {
  description = "Route tables that should receive VPN route propagation."
  value       = [aws_route_table.private.id]
}

output "nat_public_ip" {
  description = "Egress address (allow-list this on upstream services)."
  value       = aws_eip.nat.public_ip
}
