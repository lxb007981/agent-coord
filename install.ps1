# Install the coordinator onto the shared mount and register a one-minute
# self-probe on each host listed in pool.json.
#
#   $env:COORD_KEY = "C:\path\to\your_ssh_key"
#   powershell -File .\install.ps1
#
# It does not store passwords. admin.token stays on the admin PC and is not copied.

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Dest = if ($env:COORD_HOME) { $env:COORD_HOME } else { "/mnt/share/agent-coord" }
$PoolPath = Join-Path $Root "pool.json"
$User = if ($env:COORD_SSH_USER) { $env:COORD_SSH_USER } else { "root" }

function Find-CoordKey {
    if ($env:COORD_KEY) { return $env:COORD_KEY }
    $candidates = @(
        (Join-Path $HOME ".ssh\id_ed25519"),
        (Join-Path $HOME ".ssh\id_rsa")
    )
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path) { return $path }
    }
    throw "Set COORD_KEY to your SSH private key path."
}

if (-not (Test-Path -LiteralPath $PoolPath)) {
    throw "pool.json not found. Copy pool.example.json to pool.json and fill in your hosts."
}

$Key = Find-CoordKey
$pool = Get-Content -Raw -LiteralPath $PoolPath | ConvertFrom-Json
$Hosts = @()
foreach ($entry in @($pool.hosts)) {
    if ($entry -and $entry.ssh) { $Hosts += [string]$entry.ssh }
}
if ($Hosts.Count -eq 0) {
    throw "pool.json has no hosts with ssh addresses."
}
$Entry = $Hosts[0]

function Invoke-Remote([string]$TargetHost, [string]$Command) {
    & ssh -n -i $Key -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new "${User}@$TargetHost" $Command
    if ($LASTEXITCODE -ne 0) {
        throw "ssh $TargetHost failed: $LASTEXITCODE"
    }
}

Invoke-Remote $Entry "mkdir -p $Dest"
& scp -i $Key -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new `
    "$Root\coord.py" "$Root\pool.json" "$Root\RULES.md" "$Root\README.md" "$Root\使用说明.md" `
    "${User}@${Entry}:${Dest}/"
if ($LASTEXITCODE -ne 0) {
    throw "scp failed: $LASTEXITCODE"
}
Invoke-Remote $Entry "python3 $Dest/coord.py init"

$cron = "* * * * * flock -w 0 /tmp/coord-observe.lock python3 $Dest/coord.py observe-self >/dev/null 2>&1"
foreach ($target in $Hosts) {
    $installCron = "(crontab -l 2>/dev/null | grep -v $Dest/coord.py; echo '$cron') | crontab -"
    Invoke-Remote $target $installCron
    Invoke-Remote $target "python3 $Dest/coord.py observe-self"
}

Invoke-Remote $Entry "python3 $Dest/coord.py status"
Write-Host "installed at $Dest"
