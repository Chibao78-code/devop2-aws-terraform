locals {
  # Subnets are keyed by AZ, so adding or removing an AZ never renumbers or
  # replaces the subnets of the other AZs (as count would).
  public_subnets  = zipmap(var.azs, var.public_subnet_cidrs)
  private_subnets = zipmap(var.azs, var.private_subnet_cidrs)

  # AZs that get a NAT gateway: only the first AZ when one NAT gateway is
  # shared by every private subnet, otherwise every AZ. See ADR 0003.
  nat_azs = var.single_nat_gateway ? [var.azs[0]] : var.azs
}

# Region of the provider configuration, used in the S3 endpoint service name.
data "aws_region" "current" {}

resource "aws_vpc" "this" {
  # checkov:skip=CKV2_AWS_11: Flow logs cost per GB ingested; left as an extension. See ADR 0007.
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name_prefix}-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-igw"
  }
}

resource "aws_subnet" "public" {
  for_each = local.public_subnets

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value
  # Only the load balancer and NAT gateways get public addresses, and they
  # request them explicitly.
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-public-${each.key}"
    Tier = "public"
  }
}

# A subnet is public because its route table sends 0.0.0.0/0 to an internet
# gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-public"
  }
}

resource "aws_route" "public" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# Private subnets have no route to the internet gateway, so nothing on the
# internet can open a connection to the instances in them.
resource "aws_subnet" "private" {
  for_each = local.private_subnets

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-private-${each.key}"
    Tier = "private"
  }
}

# A public NAT gateway needs an Elastic IP, which AWS bills per hour as a
# public IPv4 address until the address is released.
resource "aws_eip" "nat" {
  # checkov:skip=CKV2_AWS_19: False positive. Every Elastic IP is the allocation_id of the NAT gateway with the same AZ key; with two keys Checkov 3.4.15 links only one of them. See ADR 0007.
  for_each = toset(local.nat_azs)

  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-nat-${each.key}"
  }
}

# A NAT gateway lets instances in the private subnets open outbound
# connections (packages, SSM) without having a public address. It sits in the
# public subnet of its AZ.
resource "aws_nat_gateway" "this" {
  # One NAT gateway per Elastic IP, with the same AZ keys. With one key,
  # looping over the Elastic IPs lets Checkov link the Elastic IP to its NAT
  # gateway (CKV2_AWS_19); a reference written as aws_eip.nat[each.key] does
  # not. With two keys (prod) Checkov links only one, hence the skip above.
  for_each = aws_eip.nat

  # "public" is the provider default; it is set here so the intent is visible
  # and tested. A private NAT gateway has no Elastic IP and no internet access.
  connectivity_type = "public"
  allocation_id     = each.value.allocation_id
  subnet_id         = aws_subnet.public[each.key].id

  tags = {
    Name = "${var.name_prefix}-nat-${each.key}"
  }

  # The NAT gateway reaches the internet through the internet gateway, so the
  # provider documentation recommends this explicit ordering.
  depends_on = [aws_internet_gateway.this]
}

# One route table per AZ, so that each AZ can use a NAT gateway in the same AZ.
resource "aws_route_table" "private" {
  for_each = toset(var.azs)

  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-private-${each.key}"
  }
}

resource "aws_route" "private" {
  for_each = aws_route_table.private

  route_table_id         = each.value.id
  destination_cidr_block = "0.0.0.0/0"
  # With a single NAT gateway, every AZ uses the one in the first AZ.
  nat_gateway_id = aws_nat_gateway.this[var.single_nat_gateway ? var.azs[0] : each.key].id
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private[each.key].id
}

# S3 traffic from the private subnets takes this endpoint instead of the NAT
# gateway. A gateway endpoint has no charge; the NAT gateway charges per GB.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for az in var.azs : aws_route_table.private[az].id]

  tags = {
    Name = "${var.name_prefix}-s3"
  }
}

# Taking over the default security group removes all of its rules, so nothing
# can use it by accident.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-default-do-not-use"
  }
}
