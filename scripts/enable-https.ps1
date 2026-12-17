[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Preview,
    [string]$RepositoryRoot = (Split-Path $PSScriptRoot -Parent),
    [string]$CodexHome = $(if ([string]::IsNullOrWhiteSpace($env:CODEX_HOME)) { Join-Path $HOME '.codex' } else { $env:CODEX_HOME }),
    [string]$BackupRoot = (Join-Path $HOME '.codex-skills-backups')
)

$ErrorActionPreference = 'Stop'
$providerId = 'openai-https'
$configPath = Join-Path $CodexHome 'config.toml'
$templatePath = Join-Path $RepositoryRoot 'templates\openai-https.toml'
$template = (Get-Content -Raw -LiteralPath $templatePath).Trim()
$providerTemplate = [regex]::Match($template, '(?ms)^\[model_providers\.openai-https\]\s*$.*\z').Value.Trim()
if ([string]::IsNullOrWhiteSpace($providerTemplate)) { throw "Invalid provider template: $templatePath" }

function Get-ProviderSections {
    param([string[]]$Lines)
    $sections = @()
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        if ($Lines[$index] -match '^\s*\[model_providers\.([^\]]+)\]\s*(?:#.*)?$') {
            $end = $index + 1
            while ($end -lt $Lines.Count -and $Lines[$end] -notmatch '^\s*\[') { $end++ }
            $sections += [pscustomobject]@{ Id = $Matches[1]; Start = $index; End = $end; Text = (($Lines[$index..($end - 1)]) -join "`r`n").Trim() }
        }
    }
    return $sections
}

function Get-TopLevelProvider {
    param([string[]]$Lines)
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        if ($Lines[$index] -match '^\s*\[') { break }
        if ($Lines[$index] -match '^\s*model_provider\s*=\s*(.+?)\s*(?:#.*)?$') {
            return [pscustomobject]@{ Index = $index; Line = $Lines[$index]; Value = $Matches[1].Trim('"', "'") }
        }
    }
    return $null
}

function Test-ExpectedProviderSection {
    param([string]$Actual, [string]$Expected)
    $normal = { param($text) (($text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() }) -join "`n").Trim() }
    return (& $normal $Actual) -eq (& $normal $Expected)
}

$original = if (Test-Path -LiteralPath $configPath) { Get-Content -Raw -LiteralPath $configPath } else { '' }
$lines = @($original -split "`r?`n")
if ($original.Length -eq 0) { $lines = @() }
$sections = Get-ProviderSections -Lines $lines
$otherProviders = @($sections | Where-Object { $_.Id -ne $providerId })
if ($otherProviders.Count -gt 0) {
    throw "Conflict: existing custom provider(s) detected: $($otherProviders.Id -join ', '). No changes were made."
}

$providerSection = @($sections | Where-Object { $_.Id -eq $providerId })
if ($providerSection.Count -gt 1) { throw "Conflict: duplicate [$providerId] provider sections detected. No changes were made." }
if ($providerSection.Count -eq 1 -and -not (Test-ExpectedProviderSection -Actual $providerSection[0].Text -Expected $providerTemplate)) {
    throw "Conflict: [$providerId] exists but differs from this repository's public template. No changes were made."
}

$topLevel = Get-TopLevelProvider -Lines $lines
$builtinProviders = @('openai', 'ollama', 'lmstudio', 'amazon-bedrock', 'amazon-bedrock-runtime', 'gcp')
if ($null -ne $topLevel -and $topLevel.Value -ne $providerId -and $topLevel.Value -notin $builtinProviders) {
    throw "Conflict: model_provider currently selects '$($topLevel.Value)'. No changes were made."
}

$resultLines = [System.Collections.Generic.List[string]]::new()
$resultLines.AddRange([string[]]$lines)
if ($null -ne $topLevel) {
    $resultLines[$topLevel.Index] = 'model_provider = "openai-https"'
} else {
    $resultLines.Insert(0, 'model_provider = "openai-https"')
    $resultLines.Insert(1, '')
}
if ($providerSection.Count -eq 0) {
    while ($resultLines.Count -gt 0 -and [string]::IsNullOrWhiteSpace($resultLines[$resultLines.Count - 1])) { $resultLines.RemoveAt($resultLines.Count - 1) }
    if ($resultLines.Count -gt 0) { $resultLines.Add(''); $resultLines.Add('') }
    ($providerTemplate -split "`r?`n") | ForEach-Object { $resultLines.Add($_) }
}
$updated = (($resultLines -join "`r`n").TrimEnd() + "`r`n")

if ($updated.Trim() -eq $original.Trim()) {
    Write-Host 'OpenAI HTTPS provider is already enabled with the same template.' -ForegroundColor Green
    exit 0
}

Write-Host "CONFIG $configPath"
Write-Host 'SET model_provider = "openai-https"'
if ($providerSection.Count -eq 0) { Write-Host "ADD [model_providers.$providerId]" } else { Write-Host "KEEP [model_providers.$providerId]" }
if ($Preview) {
    Write-Host 'Preview only: no backup or configuration change was made.'
    exit 0
}

$backupSession = Join-Path (Join-Path $BackupRoot 'provider') (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
if ($PSCmdlet.ShouldProcess($backupSession, "backup $configPath")) {
    New-Item -ItemType Directory -Path $backupSession -Force | Out-Null
    if (Test-Path -LiteralPath $configPath) { Copy-Item -LiteralPath $configPath -Destination (Join-Path $backupSession 'config.toml') -Force }
    [pscustomobject]@{
        created_at = (Get-Date).ToString('o')
        config_path = $configPath
        config_existed = (Test-Path -LiteralPath $configPath)
        top_level_existed = ($null -ne $topLevel)
        previous_top_level_line = if ($null -ne $topLevel) { $topLevel.Line } else { $null }
        provider_added = ($providerSection.Count -eq 0)
        expected_provider_section = $providerTemplate
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $backupSession 'provider-state.json') -Encoding utf8
}
if ($PSCmdlet.ShouldProcess($configPath, 'enable OpenAI HTTPS provider')) {
    New-Item -ItemType Directory -Path $CodexHome -Force | Out-Null
    Set-Content -LiteralPath $configPath -Value $updated -Encoding utf8
}
Write-Host "OpenAI HTTPS provider enabled. Backup: $backupSession" -ForegroundColor Green
