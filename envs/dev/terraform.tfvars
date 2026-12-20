# Inputs for the dev environment. The IP plan is in docs/conventions.md.

region      = "ap-southeast-1"
environment = "dev"

owner          = "Dinh Chi Bao"
repository_url = "https://github.com/Chibao78-code/devop2-aws-terraform"

vpc_cidr            = "10.10.0.0/16"
azs                 = ["ap-southeast-1a", "ap-southeast-1b"]
public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.0/24"]
