output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "IPv4 CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "IDs of the public subnets, in the order of azs. Available only after the public route to the internet gateway and the route table associations exist, so an internet-facing load balancer that uses them is created after the gateway is attached."
  value       = [for az in var.azs : aws_subnet.public[az].id]

  # An internet-facing load balancer depends on the internet gateway being
  # attached to the VPC of its subnets (AWS CloudFormation Template
  # Reference, DependsOn attribute, "When a DependsOn attribute is required":
  # load balancers with public addresses depend on the VPC-gateway
  # attachment). The subnet IDs are known before the gateway is attached, so
  # the load balancer would otherwise be created in parallel with it.
  # aws_route.public references the gateway, so waiting for the route also
  # waits for the gateway.
  depends_on = [
    aws_route.public,
    aws_route_table_association.public,
  ]
}

# The CIDR blocks are read from the subnets, not from the input lists, so a
# root module test can check which blocks the subnets really get. Tests cannot
# read resources inside a child module, only its outputs.
output "public_subnet_cidr_blocks" {
  description = "IPv4 CIDR blocks of the public subnets, in the order of azs."
  value       = [for az in var.azs : aws_subnet.public[az].cidr_block]
}

# A subnet ID is known as soon as the subnet exists, before its route table,
# its NAT route and the S3 endpoint are in place. An Auto Scaling Group that
# launches into these subnets would then boot instances that cannot reach
# dnf, S3 or Systems Manager, and their boot script fails. depends_on makes
# every user of this output wait until the private subnets can reach the
# internet through the NAT gateway and S3 through the gateway endpoint.
output "private_subnet_ids" {
  description = "IDs of the private subnets, in the order of azs. Available only after the private routes, the route table associations and the S3 endpoint exist, so instances launched into them can reach the internet and S3 at their first boot."
  value       = [for az in var.azs : aws_subnet.private[az].id]

  depends_on = [
    aws_route_table_association.private,
    aws_route.private,
    aws_vpc_endpoint.s3,
  ]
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
