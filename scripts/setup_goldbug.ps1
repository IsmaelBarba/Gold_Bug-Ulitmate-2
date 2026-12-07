# GoldBug Trading - Windows setup and update (no git needed).
#
# Run in PowerShell:
#   irm https://raw.githubusercontent.com/IsmaelBarba/Gold_Bug-Ulitmate-2/claude/project-thread-4t7brh/scripts/setup_goldbug.ps1 | iex
# Run it again any time to update. Your data/ and config/settings.local.json are kept.
#
# It installs to %LOCALAPPDATA%\GoldBug\app, makes sure Python 3.10+ is there,
# installs the Claude skills, and puts a "GoldBug Trading" icon on the desktop
# and in the Start menu.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$Repo   = "IsmaelBarba/Gold_Bug-Ulitmate-2"
$Branch = "claude/project-thread-4t7brh"
$Home2  = Join-Path $env:LOCALAPPDATA "GoldBug"
$App    = Join-Path $Home2 "app"
$Tmp    = Join-Path $env:TEMP ("goldbug-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force -Path $Home2, $Tmp | Out-Null

function Get-Zip($url, $name) {
    $zip = Join-Path $Tmp "$name.zip"
    Write-Host "Downloading $name..."
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    $dest = Join-Path $Tmp $name
    Expand-Archive -Path $zip -DestinationPath $dest -Force
    return (Get-ChildItem $dest -Directory | Select-Object -First 1).FullName
}

# 1. The trading system
$src = Get-Zip "https://github.com/$Repo/archive/refs/heads/$Branch.zip" "goldbug"
New-Item -ItemType Directory -Force -Path $App | Out-Null
# Copy everything except personal files, which stay as they are.
robocopy $src $App /E /NFL /NDL /NJH /NJS /NP /XD "data" /XF "settings.local.json" | Out-Null
Write-Host "Installed the trading system in $App"

# 2. Python 3.10+
function Find-Python {
    foreach ($cmd in @("py", "python")) {
        $exe = Get-Command $cmd -ErrorAction SilentlyContinue
        if (-not $exe) { continue }
        $pyArgs = @(); if ($cmd -eq "py") { $pyArgs = @("-3") }
        try {
            $path = & $exe.Source @pyArgs -c "import sys; print(sys.executable if sys.version_info >= (3, 10) else '')" 2>$null
            if ($path -and (Test-Path $path)) { return $path.Trim() }
        } catch { }
    }
    $local = Get-ChildItem (Join-Path $env:LOCALAPPDATA "Programs\Python") -Filter python.exe -Recurse -ErrorAction SilentlyContinue |
             Sort-Object FullName -Descending | Select-Object -First 1
    if ($local) { return $local.FullName }
    return $null
}
$Python = Find-Python
if (-not $Python) {
    Write-Host "Python 3.10+ not found. Installing Python 3.12 for this user (winget)..."
    try { winget install -e --id Python.Python.3.12 --scope user --accept-package-agreements --accept-source-agreements }
    catch { Write-Host "winget is not available on this PC." }
    $Python = Find-Python
    if (-not $Python) { throw "Python install did not finish. Install Python 3.12 from python.org (tick 'Add to PATH'), then run this script again." }
}
$PythonW = Join-Path (Split-Path $Python) "pythonw.exe"
if (-not (Test-Path $PythonW)) { $PythonW = $Python }
Write-Host "Using Python: $Python"
& $Python -m pip install --user --quiet --disable-pip-version-check tzdata

# 3. Claude skills (Claude Code reads %USERPROFILE%\.claude\skills)
$Skills = Join-Path $HOME ".claude\skills"
New-Item -ItemType Directory -Force -Path $Skills | Out-Null
$cts = Get-Zip "https://github.com/tradermonty/claude-trading-skills/archive/refs/heads/main.zip" "claude-trading-skills"
Copy-Item -Recurse -Force (Join-Path $cts "skills\*") $Skills
$dts = Get-Zip "https://github.com/Jakeschincariol/day-trader-skill/archive/refs/heads/main.zip" "day-trader-skill"
Get-ChildItem $dts -Directory -Filter "trader-*" | Copy-Item -Recurse -Force -Destination $Skills
Get-ChildItem (Join-Path $App "skills") -Directory -Filter "gb-*" | Copy-Item -Recurse -Force -Destination $Skills
Set-Content -Path (Join-Path $Skills "gb-common\gb_home.txt") -Value $App -Encoding ASCII
Write-Host "Installed Claude skills in $Skills (gb-*, trader-*, Claude Trading Skills)"

# 4. Icons: desktop + Start menu
$Shell = New-Object -ComObject WScript.Shell
$Icon  = Join-Path $App "assets\goldbug.ico"
function New-Shortcut($path, $arguments, $description) {
    $lnk = $Shell.CreateShortcut($path)
    $lnk.TargetPath = $PythonW
    $lnk.Arguments = $arguments
    $lnk.WorkingDirectory = $App
    $lnk.IconLocation = $Icon
    $lnk.Description = $description
    $lnk.Save()
}
$Desktop = [Environment]::GetFolderPath("Desktop")
$Start   = Join-Path ([Environment]::GetFolderPath("Programs")) "GoldBug Trading"
New-Item -ItemType Directory -Force -Path $Start | Out-Null
New-Shortcut (Join-Path $Desktop "GoldBug Trading.lnk") "-m gbsystem --app" "GoldBug Ultimate 2 trading system (live MT5)"
New-Shortcut (Join-Path $Start "GoldBug Trading.lnk") "-m gbsystem --app" "GoldBug Ultimate 2 trading system (live MT5)"
New-Shortcut (Join-Path $Start "GoldBug Trading (demo data).lnk") "-m gbsystem --app --source demo --port 8766" "Try the dashboard with synthetic data"
$upd = $Shell.CreateShortcut((Join-Path $Start "Update GoldBug Trading.lnk"))
$upd.TargetPath = "powershell.exe"
$upd.Arguments = "-NoProfile -ExecutionPolicy Bypass -Command `"irm https://raw.githubusercontent.com/$Repo/$Branch/scripts/setup_goldbug.ps1 | iex; pause`""
$upd.IconLocation = $Icon
$upd.Save()

Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
Write-Host ""
Write-Host "Done. Double-click 'GoldBug Trading' on your desktop."
Write-Host "MT5 still needs the GoldBug _gbsys indicator and the GB_Bridge EA attached (see docs/INSTALL.md)."
