<#
.SYNOPSIS
    Entry point for the JellyfinCatalogueExport scheduled task.
.DESCRIPTION
    Run this from a dedicated git worktree, never from a checkout used for development.
    It moves the worktree to the latest origin/master, then runs the exporter, so the
    task always uses the released scripts whatever branch is checked out elsewhere.
    Output goes to a log file, and any failure gives a non-zero exit code.
#>
param(
    [string]$Exporter = 'export-catalogue.ps1',
    [string]$LogPath = (Join-Path $env:LOCALAPPDATA 'JFCatalogue\export.log')
)

$ErrorActionPreference = 'Continue'
$repo = $PSScriptRoot
New-Item -ItemType Directory -Force (Split-Path $LogPath) | Out-Null
if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 1MB) {
    Move-Item -Force $LogPath "$LogPath.old"
}

function Write-Log([string]$Text) {
    Write-Host $Text
    Add-Content -Path $LogPath -Encoding UTF8 -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Text)
}

function Invoke-Git {
    & git -C $repo @args 2>&1 | ForEach-Object { Write-Log "git: $_" }
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed (exit $LASTEXITCODE)" }
}

try {
    Write-Log '--- export started'
    # A linked worktree has a .git file; a main checkout has a .git directory.
    if (-not (Test-Path (Join-Path $repo '.git') -PathType Leaf)) {
        throw "$repo is not a linked git worktree. Run this from a dedicated worktree (see README)."
    }
    if (& git -C $repo branch --show-current) {
        throw "$repo has a branch checked out. The export worktree must stay detached (see README)."
    }
    Invoke-Git fetch -q origin master
    # The last export leaves catalogue.json modified, which would block the checkout.
    Invoke-Git checkout -q -- catalogue.json
    Invoke-Git checkout -q --detach origin/master

    # Same PowerShell edition as this process, in a child so its exit code is reliable.
    $shell = (Get-Process -Id $PID).Path
    & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo $Exporter) 2>&1 |
        ForEach-Object { Write-Log "$_" }
    $code = $LASTEXITCODE
    if ($code -ne 0) { Write-Log "FAILED: $Exporter exited with $code"; exit $code }
    Write-Log '--- export finished'
    exit 0
} catch {
    Write-Log "FAILED: $_"
    exit 1
}
