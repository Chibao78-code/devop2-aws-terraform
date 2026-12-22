<#
.SYNOPSIS
    Runs the local quality gates for this repository.

.DESCRIPTION
    Steps, in order. A step is skipped when there is nothing for it to check.
      0. compare envs (dev, prod): when both exist, their top-level .tf
         files must be identical; terraform.tf may differ only in the line
         with the backend key
      1. terraform fmt -check -recursive (repository root)
      2. For every Terraform directory (bootstrap, modules/*, envs/*):
         terraform init -backend=false, terraform validate,
         and terraform test when the directory has a tests/ folder
      3. tflint --init and tflint --recursive
      4. checkov
      5. node --test in app/ when app/package.json exists

    The script stops at the first failing step, prints a summary and exits
    with that step's exit code. CI runs the same script (Task 13).

    The file is ASCII only so that Windows PowerShell 5.1 and PowerShell 7
    read it the same way.

.PARAMETER SkipTflint
    Skip the TFLint steps.

.PARAMETER SkipCheckov
    Skip the Checkov step.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\check.ps1

.EXAMPLE
    .\scripts\check.ps1 -SkipCheckov
#>
[CmdletBinding()]
param(
    [switch]$SkipTflint,
    [switch]$SkipCheckov
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Results = New-Object System.Collections.Generic.List[object]

function Add-Result {
    param([string]$Name, [string]$Status)
    $Results.Add([pscustomobject]@{ Name = $Name; Status = $Status })
}

function Write-Summary {
    Write-Host ''
    Write-Host '================ Summary ================'
    foreach ($result in $Results) {
        $color = switch ($result.Status) {
            'PASS' { 'Green' }
            'SKIP' { 'Yellow' }
            default { 'Red' }
        }
        Write-Host ('{0,-5} {1}' -f $result.Status, $result.Name) -ForegroundColor $color
    }
}

function Stop-WithFailure {
    param([string]$Name, [int]$ExitCode, [string]$Message)
    Add-Result -Name $Name -Status 'FAIL'
    Write-Summary
    Write-Host ''
    Write-Host $Message -ForegroundColor Red
    exit $ExitCode
}

function Assert-Tool {
    param([string]$Name, [string]$InstallHint)
    if (-not (Get-Command -Name $Name -ErrorAction SilentlyContinue)) {
        Stop-WithFailure -Name "tool: $Name" -ExitCode 1 -Message "Required tool '$Name' was not found on PATH. $InstallHint"
    }
}

function Invoke-Step {
    param(
        [string]$Name,
        [string]$WorkingDirectory,
        [scriptblock]$Command
    )
    Write-Host ''
    Write-Host "==> $Name" -ForegroundColor Cyan
    Push-Location -LiteralPath $WorkingDirectory
    # Native tools write progress and warnings to stderr. Windows PowerShell
    # can turn those lines into errors, so only the exit code decides.
    $ErrorActionPreference = 'Continue'
    try {
        $global:LASTEXITCODE = 0
        & $Command
        $exitCode = $global:LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = 'Stop'
        Pop-Location
    }
    if ($exitCode -ne 0) {
        Stop-WithFailure -Name $Name -ExitCode $exitCode -Message "Step failed: $Name (exit code $exitCode)"
    }
    Add-Result -Name $Name -Status 'PASS'
}

function Get-RelativePath {
    param([string]$Path)
    $relative = $Path.Substring($RepoRoot.Length).TrimStart([char[]]@('\', '/'))
    return $relative.Replace('\', '/')
}

function Get-TerraformDirectory {
    # Returns bootstrap/, modules/* and envs/* when they contain .tf files.
    $candidates = New-Object System.Collections.Generic.List[string]
    $bootstrap = Join-Path $RepoRoot 'bootstrap'
    if (Test-Path -LiteralPath $bootstrap -PathType Container) {
        $candidates.Add($bootstrap)
    }
    foreach ($parent in @('modules', 'envs')) {
        $parentPath = Join-Path $RepoRoot $parent
        if (Test-Path -LiteralPath $parentPath -PathType Container) {
            foreach ($child in (Get-ChildItem -LiteralPath $parentPath -Directory | Sort-Object Name)) {
                $candidates.Add($child.FullName)
            }
        }
    }
    foreach ($dir in $candidates) {
        $tfFiles = @(Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Extension -eq '.tf' })
        if ($tfFiles.Count -gt 0) {
            $dir
        }
    }
}

Write-Host "Repository: $RepoRoot"
$terraformDirs = @(Get-TerraformDirectory)

# 0. dev and prod must use the same root files (Task 11). Only the inputs in
# terraform.tfvars and the backend key may differ, so a change always runs in
# dev before it reaches prod and prod cannot grow logic of its own.
function Get-RootFileText {
    param([string]$Path, [switch]$WithoutBackendKey)
    $text = [System.IO.File]::ReadAllText($Path).Replace("`r", '')
    $lines = $text -split "`n"
    if ($WithoutBackendKey) {
        $lines = @($lines | Where-Object { $_ -notmatch '^\s*key\s*=' })
    }
    return ($lines -join "`n")
}

function Compare-EnvironmentRoot {
    param([string]$First, [string]$Second)
    $problems = New-Object System.Collections.Generic.List[string]
    $firstNames = @(Get-ChildItem -LiteralPath $First -File | Where-Object { $_.Extension -eq '.tf' } | ForEach-Object { $_.Name } | Sort-Object)
    $secondNames = @(Get-ChildItem -LiteralPath $Second -File | Where-Object { $_.Extension -eq '.tf' } | ForEach-Object { $_.Name } | Sort-Object)
    $firstLabel = Get-RelativePath -Path $First
    $secondLabel = Get-RelativePath -Path $Second
    foreach ($name in $firstNames) {
        if ($secondNames -notcontains $name) {
            $problems.Add("$name exists only in $firstLabel")
        }
    }
    foreach ($name in $secondNames) {
        if ($firstNames -notcontains $name) {
            $problems.Add("$name exists only in $secondLabel")
        }
    }
    foreach ($name in $firstNames) {
        if ($secondNames -notcontains $name) {
            continue
        }
        $isBackendFile = ($name -eq 'terraform.tf')
        $firstText = Get-RootFileText -Path (Join-Path $First $name) -WithoutBackendKey:$isBackendFile
        $secondText = Get-RootFileText -Path (Join-Path $Second $name) -WithoutBackendKey:$isBackendFile
        if ($firstText -cne $secondText) {
            $problems.Add("$name differs between $firstLabel and $secondLabel")
        }
    }
    return , $problems
}

$devRoot = Join-Path $RepoRoot (Join-Path 'envs' 'dev')
$prodRoot = Join-Path $RepoRoot (Join-Path 'envs' 'prod')
if ((Test-Path -LiteralPath $devRoot -PathType Container) -and (Test-Path -LiteralPath $prodRoot -PathType Container)) {
    Write-Host ''
    Write-Host '==> compare envs (dev, prod)' -ForegroundColor Cyan
    $differences = Compare-EnvironmentRoot -First $devRoot -Second $prodRoot
    if ($differences.Count -gt 0) {
        foreach ($line in $differences) {
            Write-Host "  $line" -ForegroundColor Red
        }
        Stop-WithFailure -Name 'compare envs (dev, prod)' -ExitCode 1 -Message 'envs/dev and envs/prod must have the same top-level .tf files; only the backend key line in terraform.tf may differ. Put environment differences in terraform.tfvars.'
    }
    Add-Result -Name 'compare envs (dev, prod)' -Status 'PASS'
}
else {
    Add-Result -Name 'compare envs (dev, prod): envs/prod does not exist yet' -Status 'SKIP'
}

# 1-2. Terraform formatting, validation and tests.
if ($terraformDirs.Count -eq 0) {
    Add-Result -Name 'terraform: no Terraform directories yet' -Status 'SKIP'
}
else {
    Assert-Tool -Name 'terraform' -InstallHint 'Install it with: winget install -e --id Hashicorp.Terraform'
    Invoke-Step -Name 'terraform fmt -check -recursive' -WorkingDirectory $RepoRoot -Command {
        terraform fmt -check -recursive -diff
    }
    foreach ($dir in $terraformDirs) {
        $label = Get-RelativePath -Path $dir
        Invoke-Step -Name "terraform init ($label)" -WorkingDirectory $dir -Command {
            terraform init -backend=false -input=false
        }
        Invoke-Step -Name "terraform validate ($label)" -WorkingDirectory $dir -Command {
            terraform validate
        }
        if (Test-Path -LiteralPath (Join-Path $dir 'tests') -PathType Container) {
            Invoke-Step -Name "terraform test ($label)" -WorkingDirectory $dir -Command {
                terraform test
            }
        }
        else {
            Add-Result -Name "terraform test ($label): no tests folder" -Status 'SKIP'
        }
    }
}

# 3. TFLint.
if ($terraformDirs.Count -eq 0) {
    Add-Result -Name 'tflint: no Terraform directories yet' -Status 'SKIP'
}
elseif ($SkipTflint) {
    Add-Result -Name 'tflint: skipped by -SkipTflint' -Status 'SKIP'
}
else {
    Assert-Tool -Name 'tflint' -InstallHint 'Install it with: winget install -e --id TerraformLinters.tflint'
    $tflintConfig = Join-Path $RepoRoot '.tflint.hcl'
    Invoke-Step -Name 'tflint --init' -WorkingDirectory $RepoRoot -Command {
        tflint --init "--config=$tflintConfig"
    }
    Invoke-Step -Name 'tflint --recursive' -WorkingDirectory $RepoRoot -Command {
        tflint --recursive "--config=$tflintConfig" --format=compact
    }
}

# 4. Checkov.
if ($terraformDirs.Count -eq 0) {
    Add-Result -Name 'checkov: no Terraform directories yet' -Status 'SKIP'
}
elseif ($SkipCheckov) {
    Add-Result -Name 'checkov: skipped by -SkipCheckov' -Status 'SKIP'
}
else {
    Assert-Tool -Name 'checkov' -InstallHint 'Install it with: py -m pip install --user checkov (Windows) or pip install checkov (Linux)'
    $checkovConfig = Join-Path $RepoRoot '.checkov.yaml'
    Invoke-Step -Name 'checkov' -WorkingDirectory $RepoRoot -Command {
        checkov --config-file $checkovConfig
    }
}

# 5. Application unit tests.
$appDir = Join-Path $RepoRoot 'app'
if (Test-Path -LiteralPath (Join-Path $appDir 'package.json') -PathType Leaf) {
    Assert-Tool -Name 'node' -InstallHint 'Install it with: winget install -e --id OpenJS.NodeJS.LTS'
    Invoke-Step -Name 'node --test (app)' -WorkingDirectory $appDir -Command {
        node --test
    }
}
else {
    Add-Result -Name 'node --test: no app/package.json yet' -Status 'SKIP'
}

Write-Summary
Write-Host ''
Write-Host 'All checks passed.' -ForegroundColor Green
exit 0
