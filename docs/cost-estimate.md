# Cost estimate

Status: draft. Prices are being verified; "pending" means not checked yet.

- Region: `ap-southeast-1` (Asia Pacific, Singapore)
- Pricing model: on-demand, Linux, USD, before tax
- Date checked: 2026-12-17

## 1. Unit prices

| Item | Unit | Price (USD) | Source | Date checked |
|---|---|---|---|---|
| NAT gateway | per hour | 0.059 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/natgateway.json ("Hourly charge for NAT Gateways"; data file of https://aws.amazon.com/vpc/pricing/) | 2026-12-17 |
| NAT gateway | per GB processed | 0.059 | Same file ("Charge for per GB data processed by NatGateways") | 2026-12-17 |
| Application Load Balancer | per hour | 0.0252 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/elb/USD/current/elb.json ("Application Load Balancer Hours"; data file of https://aws.amazon.com/elasticloadbalancing/pricing/) | 2026-12-17 |
| Application Load Balancer | per LCU-hour | 0.008 | Same file ("Application Load Balancer LCU Hours") | 2026-12-17 |
| Public IPv4 address, in use | per hour | 0.005 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/vpc/USD/current/vpc.json ("Hourly charge for In use Public IPv4 Addresses", Asia Pacific (Singapore)); also https://aws.amazon.com/vpc/pricing/ | 2026-12-17 |
| EC2 t3.micro, Linux | per hour | 0.0132 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/ec2-ondemand-without-sec-sel/Asia%20Pacific%20(Singapore)/Linux/index.json (key "t3 micro Asia Pacific Singapore Linux"; data file of https://aws.amazon.com/ec2/pricing/on-demand/) | 2026-12-17 |
| EC2 t3.small, Linux | per hour | 0.0264 | Same file (key "t3 small Asia Pacific Singapore Linux") | 2026-12-17 |
| EBS gp3 storage | per GB-month | 0.096 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/ebs.json ("Storage General Purpose gp3 GB Mo"; data file of https://aws.amazon.com/ebs/pricing/) | 2026-12-17 |
| CloudWatch alarm, standard resolution | per alarm-month | 0.10 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/cloudwatch/USD/current/cloudwatch.json ("Alarm Standard"; data file of https://aws.amazon.com/cloudwatch/pricing/) | 2026-12-17 |
| S3 Standard storage, first 50 TB | per GB-month | 0.025 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/s3/USD/current/s3-standard.json ("Standard Storage First 50 TB per GB Mo"; data file of https://aws.amazon.com/s3/pricing/) | 2026-12-17 |

## 2. Hourly cost of each environment while running

pending

### dev

pending

### prod

pending

## 3. Monthly cost if left running 24/7 (730 hours)

pending

## 4. Expected total project cost

pending

## 5. Cost controls already in the plan

pending

## 6. What is not included

pending

## 7. Comparison with the plan

pending
