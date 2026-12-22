# Inputs for the dev environment. The IP plan is in docs/conventions.md.

region      = "ap-southeast-1"
environment = "dev"

owner          = "Dinh Chi Bao"
repository_url = "https://github.com/Chibao78-code/devop2-aws-terraform"

vpc_cidr             = "10.10.0.0/16"
azs                  = ["ap-southeast-1a", "ap-southeast-1b"]
public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24"]
private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24"]

# One NAT gateway, in ap-southeast-1a, shared by both private subnets to save
# cost. prod uses one per AZ. See docs/adr/0003-nat-gateway-layout.md.
single_nat_gateway = true

# The app listens on this port; only the load balancer may reach it.
app_port = 3000

# Off in dev, so the environment can be torn down at the end of each session.
# prod turns it on (Task 11).
alb_deletion_protection = false

# App instances (docs/conventions.md, "Environments and IP plan").
instance_type = "t3.micro"
asg_min_size  = 2
asg_max_size  = 4

# Scaling target: requests per instance per minute (docs/conventions.md).
# A low value in dev, so a small load test makes the group scale out.
requests_per_target = 60
