# Runs scheduled-export.ps1 and publish-catalogue.ps1 against throwaway git repos.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests/scheduled-export.tests.ps1
$ErrorActionPreference = 'Continue'
$source = Split-Path $PSScriptRoot
$shell = (Get-Process -Id $PID).Path
$root = Join-Path ([IO.Path]::GetTempPath()) ('jfcat-test-' + [guid]::NewGuid().ToString('N'))
$remote = "$root/remote.git"; $dev = "$root/dev"; $export = "$root/export"; $log = "$root/log/export.log"
$script:failed = 0; $script:passed = 0

function Check([string]$Name, [bool]$Ok) {
    if ($Ok) { $script:passed++; Write-Host "PASS $Name" } else { $script:failed++; Write-Host "FAIL $Name" }
}
function G { & git -C $dev -c user.name=test -c user.email=test@example.invalid @args }
function Run([string]$Dir) {
    & $shell -NoProfile -ExecutionPolicy Bypass -File "$Dir/scheduled-export.ps1" -LogPath $log | Out-Null
    $LASTEXITCODE
}
function Set-Exporter([string]$Body) { Set-Content "$dev/export-catalogue.ps1" $Body }
$fake = @'
[IO.File]::WriteAllText("$PSScriptRoot/catalogue.json", 'DATA')
& "$PSScriptRoot/publish-catalogue.ps1" -RepoDir $PSScriptRoot
'@

try {
    New-Item -ItemType Directory $root | Out-Null
    & git init -q --bare -b master $remote
    & git init -q -b master $dev
    G config user.name test; G config user.email test@example.invalid; G config core.autocrlf false
    Copy-Item "$source/scheduled-export.ps1", "$source/publish-catalogue.ps1" $dev
    Set-Exporter $fake.Replace('DATA', 'one')
    Set-Content "$dev/catalogue.json" 'zero'
    G add -A; G commit -q -m init; G remote add origin $remote; G push -q -u origin master
    G worktree add -q --detach $export origin/master

    # The original bug: development checkout on a feature branch, with uncommitted work.
    G checkout -q -b feature/x
    Add-Content "$dev/publish-catalogue.ps1" '# uncommitted'
    $featureHead = G rev-parse HEAD
    $diff = (G diff) -join "`n"

    Check 'export succeeds' ((Run $export) -eq 0)
    Check 'catalogue reaches remote master' ((& git -C $remote show master:catalogue.json) -eq 'one')
    Check 'feature branch does not move' ((G rev-parse feature/x) -eq $featureHead)
    Check 'uncommitted work is untouched' (((G diff) -join "`n") -eq $diff)

    # New exporter merged to master: the next run must use it, despite the modified catalogue.json.
    G checkout -q -- .; G checkout -q --detach origin/master
    Set-Exporter $fake.Replace('DATA', 'two')
    G commit -q -am 'new exporter'; G push -q origin HEAD:master
    Check 'second run succeeds' ((Run $export) -eq 0)
    Check 'second run used the updated exporter' ((& git -C $remote show master:catalogue.json) -eq 'two')

    # Development checkout sitting on master: the export must not move master under it.
    G checkout -q master; G fetch -q; G merge -q --ff-only origin/master
    Set-Exporter $fake.Replace('DATA', 'three')
    G commit -q -am 'exporter three'; G push -q origin master
    Check 'run with master checked out elsewhere succeeds' ((Run $export) -eq 0)
    Check 'it still reaches remote master' ((& git -C $remote show master:catalogue.json) -eq 'three')
    Check 'the checkout on master stays clean' (-not (G status --porcelain))
    G checkout -q --detach

    $before = & git -C $remote rev-parse master
    Check 'unchanged run succeeds' ((Run $export) -eq 0)
    Check 'unchanged run makes no commit' ((& git -C $remote rev-parse master) -eq $before)

    Check 'refuses to run from the main checkout' ((Run $dev) -eq 1)
    & git -C $export checkout -q -b someone-working
    Check 'refuses to run with a branch checked out' ((Run $export) -eq 1)
    & git -C $export checkout -q --detach

    G fetch -q; G checkout -q --detach origin/master
    Set-Exporter 'Write-Error "db missing"; exit 3'
    G commit -q -am 'broken exporter'; G push -q origin HEAD:master
    Check 'exporter exit code is passed on' ((Run $export) -eq 3)
    Check 'failure is logged' ((Get-Content $log -Raw) -match 'FAILED: export-catalogue.ps1 exited with 3')

    Move-Item $remote "$remote.gone"
    Check 'unreachable remote fails' ((Run $export) -eq 1)
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
Write-Host "$script:passed passed, $script:failed failed"
exit [int]($script:failed -gt 0)
