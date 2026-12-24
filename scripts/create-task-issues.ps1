<#
.SYNOPSIS
    Creates one GitHub issue per project task (Tasks 2 to 17).

.DESCRIPTION
    Each issue holds the goal of the task and its acceptance criteria, so that
    every pull request can close the issue it implements ("Closes #N").

    Run it once, after the repository exists on GitHub and `gh auth login` is
    done. Issues whose title already exists are skipped, so a second run does
    not create duplicates.

    The file is ASCII only so that Windows PowerShell 5.1 and PowerShell 7
    read it the same way.

.PARAMETER Repository
    Target repository as OWNER/REPO. Defaults to the repository of the current
    directory, as resolved by gh.

.EXAMPLE
    .\scripts\create-task-issues.ps1 -WhatIf
    Prints the issues without calling GitHub.

.EXAMPLE
    .\scripts\create-task-issues.ps1 -Repository my-user/devop2-aws-terraform
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Repository
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$tasks = @(
    @{
        Number = 2
        Title  = 'Secure state bucket, bootstrap layer, budget'
        Goal   = 'Terraform state lives in a protected, versioned, encrypted S3 bucket with native locking, and a monthly budget emails before costs run away.'
        Criteria = @(
            'modules/secure-bucket has versioning, SSE-KMS, all four public access block settings, BucketOwnerEnforced, a bucket policy that denies requests without TLS and requests through access points, a lifecycle rule and prevent_destroy',
            'bootstrap/ creates the state bucket and a 20 USD monthly budget that ignores credits, with ACTUAL 80%, ACTUAL 100% and FORECASTED 100% email notifications',
            'Bootstrap state is migrated to bootstrap/terraform.tfstate in the bucket',
            'A second concurrent terraform run fails with "Error acquiring the state lock"',
            'CI job checks runs scripts/check.ps1 on every pull request and is required by the main ruleset',
            'ADR 0002 (state backend) and ADR 0007 (Checkov exceptions) are written'
        )
    },
    @{
        Number = 3
        Title  = 'Network, part 1: VPC, public subnets, dev root'
        Goal   = 'The dev VPC has two public subnets in two Availability Zones that reach the internet through an internet gateway, and envs/dev uses remote state.'
        Criteria = @(
            'Two public subnets with the planned CIDRs, one per AZ, map_public_ip_on_launch = false',
            'The public route table sends 0.0.0.0/0 to the internet gateway',
            'The default security group has no rules',
            'Module validation rejects one AZ and a CIDR list that does not match the AZ list',
            'envs/dev uses the S3 backend with key dev/terraform.tfstate and use_lockfile = true'
        )
    },
    @{
        Number = 4
        Title  = 'Network, part 2: private subnets, NAT gateway, S3 gateway endpoint'
        Goal   = 'Private subnets reach the internet through NAT, and S3 traffic uses a free gateway endpoint instead of NAT.'
        Criteria = @(
            'Two private subnets with the planned CIDRs',
            'single_nat_gateway = true creates one NAT gateway used by both private route tables',
            'single_nat_gateway = false creates one NAT gateway per AZ, each used by the route table of its own AZ',
            'The S3 gateway endpoint is attached to both private route tables',
            'ADR 0003 records the NAT trade-off; dev is destroyed after the demo'
        )
    },
    @{
        Number = 5
        Title  = 'Security groups'
        Goal   = 'The load balancer accepts HTTP from the internet, instances accept traffic only from the load balancer, and nothing allows SSH.'
        Criteria = @(
            'The app security group has exactly one ingress rule, from the ALB security group on the app port',
            'No rule opens port 22',
            'The ALB security group opens only port 80 from the internet',
            'Every rule is its own resource with a description'
        )
    },
    @{
        Number = 6
        Title  = 'Application Load Balancer'
        Goal   = 'A public ALB answers requests from the internet.'
        Criteria = @(
            'The ALB uses the public subnets and the ALB security group, and drops invalid header fields',
            'The HTTP listener on port 80 forwards to the target group',
            'The target group health check uses /health',
            'Deletion protection follows the input variable',
            'curl on the ALB DNS name returns 503 while no targets are registered'
        )
    },
    @{
        Number = 7
        Title  = 'Node.js app and versioned release artifact'
        Goal   = 'A small tested Node.js app is packaged and uploaded to S3 under a content-hash version.'
        Criteria = @(
            'node --test covers /health, / and 404',
            'The app reads instance metadata through IMDSv2 and shuts down cleanly on SIGTERM',
            'The artifact key is app/<env>/app-<12-character hash>.zip',
            'The artifacts bucket is created in bootstrap with the secure-bucket module',
            'ADR 0004 records the packaging and deployment approach'
        )
    },
    @{
        Number = 8
        Title  = 'IAM role for EC2'
        Goal   = 'Instances get least-privilege access: Session Manager and read access to their own environment artifacts.'
        Criteria = @(
            'The role trusts only ec2.amazonaws.com',
            'AmazonSSMManagedInstanceCore is attached',
            'The inline policy allows only s3:GetObject on app/<env>/*',
            'simulate-principal-policy shows allowed for dev artifacts and implicitDeny for prod artifacts'
        )
    },
    @{
        Number = 9
        Title  = 'Launch template and Auto Scaling Group'
        Goal   = 'Instances in private subnets run the app, and the ALB spreads requests across two Availability Zones.'
        Criteria = @(
            'Instances have no public IP, require IMDSv2 and use encrypted gp3 volumes',
            'The group uses the private subnets, the target group and ELB health checks',
            'user_data installs Node.js 24 and starts the app as a systemd service',
            'Responses through the ALB alternate between ap-southeast-1a and ap-southeast-1b'
        )
    },
    @{
        Number = 10
        Title  = 'Scaling, self-healing, zero-downtime deploys'
        Goal   = 'Evidence for problems 1, 2 and 3: the site survives an instance failure, scales with load and deploys without errors.'
        Criteria = @(
            'Target tracking on ALBRequestCountPerTarget',
            'Instance refresh with 100% minimum and 200% maximum healthy',
            'Terminating an instance keeps the site up and the group replaces it',
            'A k6 load test scales the group out and back in',
            'k6 reports 0% http_req_failed during a deploy',
            'A postmortem is written for the instance failure drill'
        )
    },
    @{
        Number = 11
        Title  = 'prod environment from the same modules'
        Goal   = 'prod is built from the same modules as dev, with different inputs only.'
        Criteria = @(
            'envs/prod has no logic that envs/dev does not have',
            'prod has two NAT gateways, t3.small instances, CIDR 10.20.0.0/16 and ALB deletion protection',
            'The runbook explains how to tear down prod'
        )
    },
    @{
        Number = 12
        Title  = 'Monitoring, alerts, cost allocation tags'
        Goal   = 'The team learns about an outage before customers do.'
        Criteria = @(
            'Four CloudWatch alarms: low-healthy-hosts (fewer healthy targets than the group minimum), target 5XX, ELB 5XX, CPU',
            'Alarms send ALARM and OK to the SNS topic devop2-alerts',
            'Stopping the app on one instance sends an alarm email, then an OK email',
            'Cost allocation tags Project and Environment are activated'
        )
    },
    @{
        Number = 13
        Title  = 'CI for pull requests with OIDC'
        Goal   = 'Every pull request is checked automatically and shows the dev and prod plans.'
        Criteria = @(
            'GitHub OIDC provider and a read-only plan role whose trust policy lists exact sub claims, without wildcards',
            'The plan job runs for dev and prod and writes the plan to the job summary with the account ID masked',
            'A pull request with a terraform fmt error cannot be merged',
            'ADR 0005 records the OIDC decision'
        )
    },
    @{
        Number = 14
        Title  = 'CD with production approval'
        Goal   = 'A merge to main deploys dev automatically; prod applies exactly the plan that was approved.'
        Criteria = @(
            'deploy-dev runs on push to main in the dev environment',
            'The prod plan is encrypted before it is uploaded as an artifact',
            'deploy-prod waits for a required reviewer and runs the saved plan',
            'Apply roles trust only their own environment sub claim',
            'ADR 0006 records the apply role permissions'
        )
    },
    @{
        Number = 15
        Title  = 'Drift detection'
        Goal   = 'Any change made outside Terraform is detected and reported.'
        Criteria = @(
            'The drift workflow runs terraform plan -detailed-exitcode for dev and prod',
            'Exit code 2 opens or updates an issue "Drift detected: <env>" with the account ID masked',
            'CloudTrail Event history identifies who made the change',
            'The runbook explains how to handle drift'
        )
    },
    @{
        Number = 16
        Title  = 'Documentation, evidence, cleanup'
        Goal   = 'A reader understands the project from the repository, every problem has evidence, and nothing billable is left running.'
        Criteria = @(
            'README links evidence for all 10 problems',
            'docs/architecture.md, ADRs and the runbook are reviewed',
            'Every relative link in README and docs points to an existing file',
            'dev and prod are destroyed; only bootstrap remains'
        )
    },
    @{
        Number = 17
        Title  = 'Optional: HTTPS with ACM and a custom domain'
        Goal   = 'The app is served over HTTPS on a custom domain.'
        Criteria = @(
            'An ACM certificate validated through DNS',
            'The 443 listener uses the certificate and a modern TLS policy',
            'The port 80 listener redirects to HTTPS with status 301',
            'Checkov skips that only existed because of plain HTTP are removed'
        )
    }
)

function Get-IssueTitle {
    param([hashtable]$Task)
    return ('Task {0:D2}: {1}' -f $Task.Number, $Task.Title)
}

# Runs a native command in its own scope with $ErrorActionPreference set to
# 'Continue', so only $LASTEXITCODE decides. Windows PowerShell 5.1 turns a
# line that a native command writes to a redirected stderr into an error
# record, and with 'Stop' that record ends the script before the exit code
# can be checked: "gh auth status" while gh is not signed in would print a
# NativeCommandError instead of this script's message. The assignment below
# is a local copy that ends with the function; the script keeps 'Stop'.
function Invoke-NativeCommand {
    param([scriptblock]$Command)
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    & $Command
}

function Get-IssueBody {
    param([hashtable]$Task)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('## Goal')
    $lines.Add('')
    $lines.Add($Task.Goal)
    $lines.Add('')
    $lines.Add('## Acceptance criteria')
    $lines.Add('')
    foreach ($criterion in $Task.Criteria) {
        $lines.Add("- [ ] $criterion")
    }
    $lines.Add('')
    $lines.Add('## Definition of done')
    $lines.Add('')
    $lines.Add('- [ ] Tests written first; `scripts/check.ps1` passes and the `checks` job is green')
    $lines.Add('- [ ] Evidence saved in `docs/evidence/` with the account ID masked')
    $lines.Add('- [ ] Billable environments destroyed at the end of the session')
    return ($lines -join "`n")
}

$ghArgs = @()
if ($Repository) {
    $ghArgs = @('--repo', $Repository)
}

$existingTitles = @()
if (-not $WhatIfPreference) {
    if (-not (Get-Command -Name 'gh' -ErrorAction SilentlyContinue)) {
        throw 'GitHub CLI (gh) was not found. Install it with: winget install -e --id GitHub.cli'
    }
    Invoke-NativeCommand { & gh auth status *> $null }
    if ($LASTEXITCODE -ne 0) {
        throw 'gh is not signed in. Run: gh auth login'
    }
    $existingTitles = @(Invoke-NativeCommand { & gh issue list @ghArgs --state all --limit 500 --json title --jq '.[].title' })
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not list the existing issues. Check the repository name and your access.'
    }
}

$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
$created = 0
$skipped = 0

foreach ($task in $tasks) {
    $title = Get-IssueTitle -Task $task
    if ($existingTitles -contains $title) {
        Write-Host "SKIP    $title (already exists)" -ForegroundColor Yellow
        $skipped++
        continue
    }
    $body = Get-IssueBody -Task $task
    if ($PSCmdlet.ShouldProcess($title, 'Create GitHub issue')) {
        $bodyFile = [System.IO.Path]::GetTempFileName()
        try {
            [System.IO.File]::WriteAllText($bodyFile, $body, $utf8NoBom)
            Invoke-NativeCommand { & gh issue create @ghArgs --title $title --body-file $bodyFile }
            if ($LASTEXITCODE -ne 0) {
                throw "gh issue create failed for: $title"
            }
        }
        finally {
            Remove-Item -LiteralPath $bodyFile -ErrorAction SilentlyContinue
        }
        Write-Host "CREATED $title" -ForegroundColor Green
        $created++
    }
    else {
        Write-Host ''
        Write-Host "=== $title"
        Write-Host $body
    }
}

if (-not $WhatIfPreference) {
    Write-Host ''
    Write-Host "Created: $created, skipped: $skipped"
}
