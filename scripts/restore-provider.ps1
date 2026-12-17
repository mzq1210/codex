[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Preview,
    [string]$CodexHome = $(if ([string]::IsNullOrWhiteSpace($env:CODEX_HOME)) { Join-Path $HOME '.codex' } else { $env:CODEX_HOME }),
    [string]$BackupRoot = (Join-Path $HOME '.codex-skills-backups'),
    [string]$BackupPath
)

$ErrorActionPreference = 'Stop'
$providerId = 'openai-https'

function Get-ProviderSection {
    param([string[]]$Lines)
    $found = @()
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        if ($Lines[$index] -match '^\s*\[model_providers\.openai-https\]\s*(?:#.*)?$') {
            $end = $index + 1
            while ($end -lt $Lines.Count -and $Lines[$end] -notmatch '^\s*\[') { $end++ }
            $found += [pscustomobject]@{ Start = $index; End = $end; Text = (($Lines[$index..($end - 1)]) -join "`r`n").Trim() }
        }
    }
    if ($found.Count -ne 1) { throw "Expected exactly one [$providerId] section; found $($found.Count). Restore stopped." }
    return $found[0]
}

function Get-TopLevelProvider {
    param([string[]]$Lines)
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        if ($Lines[$index] -match '^\s*\[') { break }
        if ($Lines[$index] -match '^\s*model_provider\s*=\s*(.+?)\s*(?:#.*)?$') {
            return [pscustomobject]@{ Index = $index; Value = $Matches[1].Trim('"', "'") }
        }
    }
    throw 'Top-level model_provider is missing; restore stopped.'
}

function Normalize-Section {
    param([string]$Text)
    (($Text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() }) -join "`n").Trim()
}

if ([string]::IsNullOrWhiteSpace($BackupPath)) {
    $providerRoot = Join-Path $BackupRoot 'provider'
    $BackupPath = Get-ChildItem -LiteralPath $providerRoot -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'provider-state.json') } |
        Select-Object -First 1 -ExpandProperty FullName
}
if ([string]::IsNullOrWhiteSpace($BackupPath)) { throw 'No provider backup was found. Supply -BackupPath explicitly.' }

$statePath = Join-Path $BackupPath 'provider-state.json'
if (-not (Test-Path -LiteralPath $statePath)) { throw "Provider backup manifest not found: $statePath" }
$state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
$configPath = Join-Path $CodexHome 'config.toml'
if (-not (Test-Path -LiteralPath $configPath)) { throw "Current config is missing: $configPath" }

$original = Get-Content -Raw -LiteralPath $configPath
$lines = [System.Collections.Generic.List[string]]::new()
$lines.AddRange([string[]]($original -split "`r?`n"))
$section = Get-ProviderSection -Lines $lines
if ((Normalize-Section $section.Text) -ne (Normalize-Section $state.expected_provider_section)) {
    throw "Conflict: [$providerId] has changed since enablement. Restore stopped to preserve later edits."
}
$topLevel = Get-TopLevelProvider -Lines $lines
if ($topLevel.Value -ne $providerId) { throw "Conflict: model_provider is '$($topLevel.Value)', not '$providerId'. Restore stopped." }

Write-Host "RESTORE provider changes from $BackupPath"
if ($Preview) { Write-Host 'Preview only: no configuration change was made.'; exit 0 }

$restoreBackup = Join-Path (Join-Path $BackupRoot 'provider-restore') (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
if ($PSCmdlet.ShouldProcess($restoreBackup, "backup current $configPath before restore")) {
    New-Item -ItemType Directory -Path $restoreBackup -Force | Out-Null
    Copy-Item -LiteralPath $configPath -Destination (Join-Path $restoreBackup 'config.toml') -Force
}

$lines.RemoveRange($section.Start, $section.End - $section.Start)
$topLevel = Get-TopLevelProvider -Lines $lines
if ($state.top_level_existed) {
    $lines[$topLevel.Index] = [string]$state.previous_top_level_line
} else {
    $lines.RemoveAt($topLevel.Index)
}
$updated = (($lines -join "`r`n").Trim() + "`r`n")
if ($PSCmdlet.ShouldProcess($configPath, 'restore previous model provider selection')) {
    if (-not $state.config_existed -and [string]::IsNullOrWhiteSpace($updated)) {
        Remove-Item -LiteralPath $configPath -Force
    } else {
        Set-Content -LiteralPath $configPath -Value $updated -Encoding utf8
    }
}
Write-Host "Provider restored. Current config backup: $restoreBackup" -ForegroundColor Green
