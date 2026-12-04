# AI-assisted OpenAI Codex, 2026-12-02. Optional localhost launcher.
$ErrorActionPreference='Stop'
Write-Host 'SwingLab: http://localhost:8765/SwingLab.html'
Write-Host 'Open that address in Chrome or Edge. Keep this window open; Ctrl+C stops the server.'
python -m http.server 8765 --bind 127.0.0.1 --directory $PSScriptRoot
