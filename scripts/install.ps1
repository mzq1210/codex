[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Preview,
    [string]$RepositoryRoot = (Split-Path $PSScriptRoot -Parent),
    [string]$SkillsRoot = (Join-Path $HOME '.agents\skills'),
    [string]$CodexHome = $(if ([string]::IsNullOrWhiteSpace($env:CODEX_HOME)) { Join-Path $HOME '.codex' } else { $env:CODEX_HOME }),
    [string]$BackupRoot = (Join-Path $HOME '.codex-skills-backups'),
    [string]$RestoreBackup
)

$ErrorActionPreference = 'Stop'

function Test-SameFile {
    param([string]$Left, [string]$Right)
    (Test-Path -LiteralPath $Left) -and
    (Test-Path -LiteralPath $Right) -and
    ((Get-FileHash -LiteralPath $Left -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $Right -Algorithm SHA256).Hash)
}

function Get-ManagedBlock {
    param([string]$Template)
    "<!-- codex-skills:begin managed instructions -->`r`n$Template`r`n<!-- codex-skills:end managed instructions -->"
}

function Get-AgentMergeResult {
    param([string]$Existing, [string]$Template)
    $block = Get-ManagedBlock -Template $Template
    $pattern = '(?s)<!-- codex-skills:begin managed instructions -->.*?<!-- codex-skills:end managed instructions -->'
    if ([string]::IsNullOrWhiteSpace($Existing)) { return $block }
    if ($Existing -match $pattern) { return [regex]::Replace($Existing, $pattern, $block, 1) }
    return $Existing.TrimEnd() + "`r`n`r`n" + $block + "`r`n"
}

function Restore-InstallBackup {
    param([string]$Path)
    $manifestPath = Join-Path $Path 'install-state.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { throw "Install backup manifest not found: $manifestPath" }
    $state = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
    foreach ($entry in $state.entries) {
        if (-not $entry.existed) {
            Write-Warning "No prior copy existed for $($entry.target); it is intentionally not deleted. Remove it manually only if desired."
            continue
        }
        if ($PSCmdlet.ShouldProcess($entry.target, 'restore from install backup')) {
            $parent = Split-Path -Parent $entry.target
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
            if ($entry.kind -eq 'directory') {
                Copy-Item -LiteralPath $entry.backup -Destination $parent -Recurse -Force
            } else {
                Copy-Item -LiteralPath $entry.backup -Destination $entry.target -Force
            }
        }
    }
    Write-Host "Restored backed-up files from: $Path" -ForegroundColor Green
}

if ($RestoreBackup) {
    Restore-InstallBackup -Path $RestoreBackup
    exit 0
}

$manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $RepositoryRoot 'sync-manifest.psd1')
$sourceRoot = Join-Path $RepositoryRoot 'skills'
$operations = @()

foreach ($skill in $manifest.AllowedSkills) {
    $sourceSkill = Join-Path $sourceRoot $skill
    $targetSkill = Join-Path $SkillsRoot $skill
    if (-not (Test-Path -LiteralPath (Join-Path $sourceSkill 'SKILL.md'))) {
        throw "Repository skill is missing or invalid: $sourceSkill"
    }
    $filesToCopy = @()
    Get-ChildItem -LiteralPath $sourceSkill -File -Recurse | ForEach-Object {
        $relative = $_.FullName.Substring($sourceSkill.Length + 1)
        $target = Join-Path $targetSkill $relative
        if (-not (Test-SameFile -Left $_.FullName -Right $target)) {
            $filesToCopy += [pscustomobject]@{ Source = $_.FullName; Target = $target }
        }
    }
    if ($filesToCopy.Count -gt 0) {
        $operations += [pscustomobject]@{ Kind = 'skill'; Name = $skill; Target = $targetSkill; Files = $filesToCopy }
    }
}

$templatePath = Join-Path $RepositoryRoot $manifest.ManagedInstruction
$template = Get-Content -Raw -LiteralPath $templatePath
$agentPath = Join-Path $CodexHome 'AGENTS.md'
$existingAgent = if (Test-Path -LiteralPath $agentPath) { Get-Content -Raw -LiteralPath $agentPath } else { '' }
$mergedAgent = Get-AgentMergeResult -Existing $existingAgent -Template $template
if ($existingAgent -ne $mergedAgent) {
    $operations += [pscustomobject]@{ Kind = 'agents'; Name = 'AGENTS.md'; Target = $agentPath; Content = $mergedAgent }
}

if ($operations.Count -eq 0) {
    Write-Host 'Nothing to install; allowed skills and managed instructions are already current.'
    exit 0
}

foreach ($operation in $operations) {
    if ($operation.Kind -eq 'skill') {
        Write-Host "INSTALL $($operation.Name): $($operation.Files.Count) changed file(s)"
    } else {
        Write-Host 'MERGE user-level AGENTS.md without replacing existing local rules'
    }
}
if ($Preview) {
    Write-Host 'Preview only: no backups or files were created.'
    exit 0
}

$backupSession = Join-Path (Join-Path $BackupRoot 'install') (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
$backupEntries = @()
foreach ($operation in $operations) {
    $exists = Test-Path -LiteralPath $operation.Target
    $backupPath = Join-Path $backupSession $(if ($operation.Kind -eq 'skill') { "skills\$($operation.Name)" } else { 'codex\AGENTS.md' })
    $backupEntries += [pscustomobject]@{ kind = if ($operation.Kind -eq 'skill') { 'directory' } else { 'file' }; target = $operation.Target; existed = $exists; backup = $backupPath }
    if ($exists -and $PSCmdlet.ShouldProcess($backupPath, "backup $($operation.Target)")) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $backupPath) -Force | Out-Null
        Copy-Item -LiteralPath $operation.Target -Destination $backupPath -Recurse -Force
    }
}
if ($PSCmdlet.ShouldProcess($backupSession, 'write install backup manifest')) {
    New-Item -ItemType Directory -Path $backupSession -Force | Out-Null
    [pscustomobject]@{ created_at = (Get-Date).ToString('o'); entries = $backupEntries } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $backupSession 'install-state.json') -Encoding utf8
}

foreach ($operation in $operations) {
    if ($operation.Kind -eq 'skill') {
        foreach ($file in $operation.Files) {
            if ($PSCmdlet.ShouldProcess($file.Target, 'install allowed skill file')) {
                New-Item -ItemType Directory -Path (Split-Path -Parent $file.Target) -Force | Out-Null
                Copy-Item -LiteralPath $file.Source -Destination $file.Target -Force
            }
        }
    } elseif ($PSCmdlet.ShouldProcess($operation.Target, 'merge managed user-level instructions')) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $operation.Target) -Force | Out-Null
        Set-Content -LiteralPath $operation.Target -Value $operation.Content -Encoding utf8
    }
}

Write-Host "Installation completed. Backup: $backupSession" -ForegroundColor Green
