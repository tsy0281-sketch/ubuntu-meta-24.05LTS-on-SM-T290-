# Start the PC side of the gtowifi serial network tunnel.
# The tablet's second ACM port shows up as a COM port ("USB Serial Device"); the first one is the console.
# Keep this window open while you want the tablet to have internet.

$ErrorActionPreference = 'Continue'
$here = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$libs = Join-Path $here 'pylibs'
$log  = Join-Path $here 'tunnel-pc.log'

function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }

# ---------- 1. find a real python ----------
$cand = @()
$cand += (Get-ChildItem "$env:LOCALAPPDATA\Programs\Python" -Directory -ErrorAction SilentlyContinue |
          Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'python.exe' })
$cand += "$env:LOCALAPPDATA\Microsoft\WindowsApps\python.exe"
$cand += (Get-ChildItem 'C:\Program Files' -Directory -Filter 'Python3*' -ErrorAction SilentlyContinue |
          ForEach-Object { Join-Path $_.FullName 'python.exe' })
$py = $null
foreach ($p in $cand) { if (Test-Path -LiteralPath $p) { $py = $p; break } }
if (-not $py) {
    $g = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($g -and $g.Source -notlike '*\WindowsApps\python.exe') { $py = $g.Source }
}
if (-not $py) { Say 'No Python found. Install Python 3 from python.org, then run this again.' 'Red'; exit 1 }
Say "python: $py" 'DarkGray'

# ---------- 2. make sure pyserial is available ----------
$probe = & $py -c "import sys; sys.path.insert(0,r'$libs'); import serial" 2>&1
if ($LASTEXITCODE -ne 0) {
    Say 'Installing pyserial (one time)...' 'Yellow'
    & $py -m pip install --target $libs pyserial --quiet 2>&1 | Out-Null
    $probe = & $py -c "import sys; sys.path.insert(0,r'$libs'); import serial" 2>&1
    if ($LASTEXITCODE -ne 0) { Say "pyserial install failed: $probe" 'Red'; exit 1 }
}
$env:PYTHONPATH = $libs

# ---------- 3. pick the tablet's second ACM port ----------
$ports = [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object -Unique
Say ("ports: " + ($ports -join ' ')) 'DarkGray'
$com = $args[0]
if (-not $com) {
    if ($ports.Count -eq 0) { Say 'No COM port at all. Is the tablet plugged in with a data cable?' 'Red'; exit 1 }
    $com = $ports | Sort-Object { [int]($_ -replace 'COM', '') } | Select-Object -Last 1
    Say "auto-picked $com (usually the highest port number = the second ACM port)." 'DarkGray'
    Say 'If that turns out to be the console port, run:  .\start-tunnel.ps1 COM17' 'DarkGray'
}
try {
    $sp = New-Object System.IO.Ports.SerialPort($com, 115200, 'None', 8, 'One')
    $sp.Open(); $sp.Close()
} catch {
    Say "cannot open $com : $($_.Exception.Message)" 'Red'
    Say 'Maybe the tunnel is already running in another window, or the tablet rebooted (then ports change).' 'Yellow'
    Read-Host 'Press Enter to close'; exit 1
}
Say "using COM port: $com" 'Cyan'

# ---------- 4. run, tee to log ----------
Say 'Tunnel running. Leave this window open. Press Ctrl+C to stop.' 'Green'
Write-Host ''
& $py -u (Join-Path $here 'tunnel.py') pc $com 2>&1 | Tee-Object -FilePath $log -Append
Write-Host ''
Say 'Tunnel stopped.' 'Yellow'
Read-Host 'Press Enter to close'
