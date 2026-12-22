# Inputs for the prod environment. The IP plan is in docs/conventions.md.
# The .tf files of this folder are the same as in envs/dev; only these
# inputs and the backend key differ.

region      = "ap-southeast-1"
environment = "prod"

owner          = "Dinh Chi Bao"
repository_url = "https://github.com/Chibao78-code/devop2-aws-terraform"

vpc_cidr             = "10.20.0.0/16"
azs                  = ["ap-southeast-1a", "ap-southeast-1b"]
public_subnet_cidrs  = ["10.20.0.0/24", "10.20.1.0/24"]
private_subnet_cidrs = ["10.20.10.0/24", "10.20.11.0/24"]

# One NAT gateway per AZ, so the loss of one AZ does not cut the private
# subnet of the other AZ off from the internet. See
# docs/adr/0003-nat-gateway-layout.md.
single_nat_gateway = false

# The app listens on this port; only the load balancer may reach it.
app_port = 3000

# On in prod: AWS refuses to delete the load balancer until it is turned off.
# To tear prod down, see docs/runbook.md, "Tear down prod (Task 11)".
alb_deletion_protection = true

# App instances (docs/conventions.md, "Environments and IP plan").
instance_type = "t3.small"
asg_min_size  = 2
asg_max_size  = 6

# Scaling target: requests per instance per minute (docs/conventions.md).
requests_per_target = 500
