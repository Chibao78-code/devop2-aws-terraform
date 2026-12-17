# TFLint configuration shared by every Terraform directory in this repository.
#
# scripts/check.ps1 passes this file with an absolute --config path, because
# `tflint --recursive` otherwise looks for a separate .tflint.hcl in each
# directory it inspects.

config {
  # Also inspect local module calls (modules/*) made from bootstrap/ and envs/*.
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

# Rules outside the "recommended" preset that enforce docs/conventions.md.

rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_naming_convention" {
  enabled = true
}

rule "terraform_standard_module_structure" {
  enabled = true
}

rule "terraform_comment_syntax" {
  enabled = true
}
