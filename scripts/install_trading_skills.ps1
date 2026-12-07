# Install Claude Trading Skills (tradermonty/claude-trading-skills, MIT) for Claude Code on Windows.
$ErrorActionPreference = "Stop"
$dest = Join-Path $HOME ".claude\skills"
$tmp = Join-Path $env:TEMP ("cts-" + [guid]::NewGuid())
git clone --depth 1 https://github.com/tradermonty/claude-trading-skills.git $tmp
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Recurse -Force (Join-Path $tmp "skills\*") $dest
Remove-Item -Recurse -Force $tmp
Write-Host "Installed skills into $dest"
