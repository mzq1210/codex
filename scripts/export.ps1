[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Preview,
    [string]$SourceRoot = (Join-Path $HOME '.agents\skills'),
    [string]$RepositoryRoot = (Split-Path $PSScriptRoot -Parent)
)

$ErrorActionPreference = 'Stop'

function Test-SameFile {
    param([string]$Left, [string]$Right)
    (Test-Path -LiteralPath $Left) -and
    (Test-Path -LiteralPath $Right) -and
    ((Get-FileHash -LiteralPath $Left -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $Right -Algorithm SHA256).Hash)
}

$manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $RepositoryRoot 'sync-manifest.psd1')
$destinationRoot = Join-Path $RepositoryRoot 'skills'
$changes = @()

foreach ($skill in $manifest.AllowedSkills) {
    $sourceSkill = Join-Path $SourceRoot $skill
    if (-not (Test-Path -LiteralPath (Join-Path $sourceSkill 'SKILL.md'))) {
        throw "Allowed source skill is missing or invalid: $sourceSkill"
    }

    Get-ChildItem -LiteralPath $sourceSkill -File -Recurse | ForEach-Object {
        $relative = $_.FullName.Substring($sourceSkill.Length + 1)
        $destination = Join-Path (Join-Path $destinationRoot $skill) $relative
        if (-not (Test-SameFile -Left $_.FullName -Right $destination)) {
            $changes += [pscustomobject]@{
                Action = if (Test-Path -LiteralPath $destination) { 'UPDATE' } else { 'ADD' }
                Source = $_.FullName
                Destination = $destination
            }
        }
    }
}

if ($changes.Count -eq 0) {
    Write-Host 'No allowed skill changes to export.'
    exit 0
}

$changes | ForEach-Object { Write-Host "$($_.Action) $($_.Destination)" }
if ($Preview) {
    Write-Host 'Preview only: no files were changed.'
    exit 0
}

foreach ($change in $changes) {
    $directory = Split-Path -Parent $change.Destination
    if ($PSCmdlet.ShouldProcess($change.Destination, "$($change.Action) allowed skill file")) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Copy-Item -LiteralPath $change.Source -Destination $change.Destination -Force
    }
}

Write-Host 'Export completed. Review changes with git status; this script never runs git push.' -ForegroundColor Green
