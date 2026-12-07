# Install Claude Trading Skills (tradermonty/claude-trading-skills, MIT) for Claude Code on Windows.
$ErrorActionPreference = "Stop"
$dest = Join-Path $HOME ".claude\skills"
$tmp = Join-Path $env:TEMP ("cts-" + [guid]::NewGuid())
git clone --depth 1 https://github.com/tradermonty/claude-trading-skills.git $tmp
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Recurse -Force (Join-Path $tmp "skills\*") $dest
# day-trader-skill (Jakeschincariol/day-trader-skill, MIT): 11 trader-* skills incl. trader-timemachine
$tmp2 = Join-Path $env:TEMP ("dts-" + [guid]::NewGuid())
git clone --depth 1 https://github.com/Jakeschincariol/day-trader-skill.git $tmp2
Get-ChildItem $tmp2 -Directory -Filter "trader-*" | Copy-Item -Recurse -Force -Destination $dest
Remove-Item -Recurse -Force $tmp, $tmp2
# gb-* skills: the day-trader skills adapted to MT5 + GoldBug (this repository)
$repo = Split-Path -Parent $PSScriptRoot
Get-ChildItem (Join-Path $repo "skills") -Directory -Filter "gb-*" | Copy-Item -Recurse -Force -Destination $dest
Set-Content -Path (Join-Path $dest "gb-common\gb_home.txt") -Value $repo -Encoding ASCII
Write-Host "Installed skills into $dest"
