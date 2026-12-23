# Non-secret settings for the bootstrap layer.
# The emails come from the TF_VAR_budget_email and TF_VAR_alert_email
# environment variables. Never set activate_cost_allocation_tags here:
# terraform test reads this file, and the bootstrap tests expect false. Switch
# the tags on in the Billing console, or with -var on every bootstrap plan; see
# docs/runbook.md, "Activate the cost allocation tags".

owner = "Dinh Chi Bao"

repository_url = "https://github.com/Chibao78-code/devop2-aws-terraform"

# Owner ID 193848033 and repository ID 1500449476 come from the public GitHub
# API, https://api.github.com/repos/Chibao78-code/devop2-aws-terraform (read
# 2026-12-22). The repository was created after 2026-07-15, so its OIDC tokens
# use the immutable subject format with both IDs.
github_oidc_subject_prefix = "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476"
