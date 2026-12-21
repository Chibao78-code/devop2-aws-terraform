output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "IPv4 CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "IDs of the public subnets, in the order of azs."
  value       = [for az in var.azs : aws_subnet.public[az].id]
}

# The CIDR blocks are read from the subnets, not from the input lists, so a
# root module test can check which blocks the subnets really get. Tests cannot
# read resources inside a child module, only its outputs.
output "public_subnet_cidr_blocks" {
  description = "IPv4 CIDR blocks of the public subnets, in the order of azs."
  value       = [for az in var.azs : aws_subnet.public[az].cidr_block]
}

output "private_subnet_ids" {
  description = "IDs of the private subnets, in the order of azs."
  value       = [for az in var.azs : aws_subnet.private[az].id]
}

output "private_subnet_cidr_blocks" {
  description = "IPv4 CIDR blocks of the private subnets, in the order of azs."
  value       = [for az in var.azs : aws_subnet.private[az].cidr_block]
}

output "private_route_table_ids" {
  description = "IDs of the private route tables, one per AZ, in the order of azs."
  value       = [for az in var.azs : aws_route_table.private[az].id]
}

output "nat_gateway_ids" {
  description = "IDs of the NAT gateways: one in the first AZ when single_nat_gateway is true, otherwise one per AZ in the order of azs."
  value       = [for az in local.nat_azs : aws_nat_gateway.this[az].id]
}

output "s3_endpoint_id" {
  description = "ID of the S3 gateway endpoint attached to the private route tables."
  value       = aws_vpc_endpoint.s3.id
}
