# Talk to the shared coordinator from Windows.
# The coordinator itself runs on the servers, where /mnt/share is mounted.
# SSH targets are the ssh fields in the parent directory's pool.json.
# Hosts with frozen=true or enabled=false are skipped.
#
#   powershell -File client\coord.ps1 status
#   powershell -File client\coord.ps1 submit --owner <id> --purpose "grpo" --nodes 2 --hours 6
#   powershell -File client\coord.ps1 run --owner <id> --purpose "grpo" --nodes 1 --hours 3 -- bash train.sh
#
# -SkipProbe skips the NPU refresh. Use it only after the per-host cron is installed.
# COORD_KEY overrides the SSH private key path.

$ErrorActionPreference = "Continue"
function Find-CoordKey {
    if ($env:COORD_KEY) { return $env:COORD_KEY }
    $candidates = @(
        (Join-Path $HOME ".ssh\id_ed25519"),
        (Join-Path $HOME ".ssh\id_rsa")
    )
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path) { return $path }
    }
    Write-Error "Set COORD_KEY to your SSH private key path."
    exit 1
}
$Key = Find-CoordKey
if (-not $env:COORD_HOME) {
    Write-Error "Set COORD_HOME to <管理目录>/agent-coord on the shared disk."
    exit 1
}
$CoordHome = $env:COORD_HOME
$RemotePy = "python3 $CoordHome/coord.py"
$PoolPath = Join-Path (Split-Path -Parent $PSScriptRoot) "pool.json"
$SshUser = if ($env:COORD_SSH_USER) { $env:COORD_SSH_USER } else { "root" }

function Test-JsonTrue($Value) {
    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return [bool]$Value }
    return "$Value".Trim().ToLower() -eq "true"
}

function Test-JsonFalse($Value) {
    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return -not [bool]$Value }
    return "$Value".Trim().ToLower() -eq "false"
}

if (-not (Test-Path -LiteralPath $PoolPath)) {
    Write-Error "pool.json not found: $PoolPath"
    exit 1
}
try {
    $pool = Get-Content -Raw -LiteralPath $PoolPath | ConvertFrom-Json
} catch {
    Write-Error "cannot read pool.json: $PoolPath"
    exit 1
}
$Hosts = @()
foreach ($entry in @($pool.hosts)) {
    if (-not $entry -or -not $entry.ssh) { continue }
    $names = @($entry.PSObject.Properties.Name)
    $frozen = $false
    if ($names -contains "frozen") { $frozen = Test-JsonTrue $entry.frozen }
    $enabled = $true
    if ($names -contains "enabled" -and (Test-JsonFalse $entry.enabled)) { $enabled = $false }
    if ($frozen -or -not $enabled) { continue }
    $Hosts += [string]$entry.ssh
}
if ($Hosts.Count -eq 0) {
    Write-Error "no usable host in pool.json: every host is frozen or disabled"
    exit 1
}

function ConvertTo-RemoteArg([string]$Text) {
    return "'" + ($Text -replace "'", "'\''") + "'"
}

$skip = $false
$forward = @()
foreach ($item in $args) {
    if ($item -eq "-SkipProbe") {
        $skip = $true
        continue
    }
    $forward += $item
}
if ($forward.Count -eq 0) {
    $forward = @("status")
}

$isAdmin = $forward[0] -eq "admin"
if ($isAdmin) {
    # Pool edits do not need a fresh NPU probe, and init must work before cron exists.
    $skip = $true
}
$needsToken = $false
if ($isAdmin) {
    $needsToken = $true
    if ($forward.Count -ge 2 -and $forward[1] -eq "init" -and ($forward -notcontains "--rotate")) {
        $needsToken = $false
    }
}
$tokenPrefix = ""
if ($needsToken) {
    $token = $env:COORD_ADMIN_TOKEN
    $tokenPath = Join-Path (Split-Path -Parent $PSScriptRoot) "admin.token"
    if (-not $token -and (Test-Path $tokenPath)) {
        $token = (Get-Content -Raw -Path $tokenPath).Trim()
    }
    if (-not $token) {
        Write-Error "missing admin token. Run: coord.ps1 admin init --owner <id>"
        exit 1
    }
    $tokenPrefix = "COORD_ADMIN_TOKEN=$(ConvertTo-RemoteArg $token) "
}

$remote = ($forward | ForEach-Object { ConvertTo-RemoteArg $_ }) -join " "
$remoteCmd = "$tokenPrefix$RemotePy $remote"

if (-not $skip) {
    $jobs = @()
    foreach ($target in $Hosts) {
        $jobs += Start-Job -ScriptBlock {
            param($KeyPath, $TargetHost, $Py)
            $user = if ($env:COORD_SSH_USER) { $env:COORD_SSH_USER } else { "root" }
            & ssh -n -i $KeyPath -o BatchMode=yes -o ConnectTimeout=12 -o StrictHostKeyChecking=accept-new "${user}@$TargetHost" "$Py observe-self"
        } -ArgumentList $Key, $target, $RemotePy
    }
    Wait-Job $jobs -Timeout 100 | Out-Null
    Remove-Job $jobs -Force -ErrorAction SilentlyContinue
}

$captureInit = $isAdmin -and ($forward.Count -ge 2) -and ($forward[1] -eq "init")
foreach ($target in $Hosts) {
    if ($captureInit) {
        $output = & ssh -n -i $Key -o BatchMode=yes -o ConnectTimeout=12 -o StrictHostKeyChecking=accept-new "${SshUser}@$target" $remoteCmd 2>&1 | Out-String
        $code = $LASTEXITCODE
        if ($code -eq 255) {
            continue
        }
        $tokenPath = Join-Path (Split-Path -Parent $PSScriptRoot) "admin.token"
        foreach ($line in ($output -split "`r?`n")) {
            if ($line -match '^ADMIN_TOKEN\s+(\S+)') {
                Set-Content -Path $tokenPath -Value $Matches[1] -Encoding ascii -NoNewline
                Write-Host "token saved to $tokenPath"
                continue
            }
            if ($line) {
                Write-Host $line
            }
        }
        exit $code
    }
    & ssh -n -i $Key -o BatchMode=yes -o ConnectTimeout=12 -o StrictHostKeyChecking=accept-new "${SshUser}@$target" $remoteCmd
    if ($LASTEXITCODE -ne 255) {
        exit $LASTEXITCODE
    }
}
Write-Error "coordinator hosts are unreachable"
exit 255
