# Stops the Betelgeuse bel-server.exe process.
$ErrorActionPreference = 'Stop'

$targets = Get-Process -Name 'bel-server' -ErrorAction SilentlyContinue
if (-not $targets) {
    Write-Host "nothing to stop: no bel-server process is running."
    exit 0
}

foreach ($p in $targets) {
    try {
        Stop-Process -Id $p.Id -Force -ErrorAction Stop
        Write-Host "stopped $($p.ProcessName) (pid $($p.Id))"
    }
    catch {
        Write-Warning "could not stop pid $($p.Id): $($_.Exception.Message)"
    }
}

Start-Sleep -Seconds 2
$left = @(Get-Process -Name 'bel-server' -ErrorAction SilentlyContinue).Count
Write-Host "bel-server processes left: $left"
