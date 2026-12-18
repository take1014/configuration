# Windows setup: Claude Code (CLI) / GitHub Copilot CLI / vim (vim-plug + plugins) / VS Code settings + extensions
# Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File .\install_all.ps1
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
. (Join-Path $PSScriptRoot '..\common\lib.ps1')

# Install the CLI + place CLAUDE.md / agents
& "..\claude\install.ps1"

# Install GitHub Copilot CLI with npm (+ Node.js 22+ if missing)
& "..\copilot\install.ps1"

Write-Host "== vim =="
if (-not (Get-Command vim -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] 'vim' command not found. Install vim first (e.g. winget install vim.vim) and re-run."
    exit 1
}
New-Item "$HOME/vimfiles/autoload" -ItemType Directory -Force | Out-Null
iwr -useb https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim | ni "$HOME/vimfiles/autoload/plug.vim" -Force
Copy-IfChanged ".\.vimrc" "$HOME\.vimrc"
if (-not (Get-Command ag -ErrorAction SilentlyContinue)) {
    Write-Host "[WARN] 'ag' (the_silver_searcher) not found; :Ag is unavailable in vim. Install it (e.g. 'scoop install ag') to enable it."
}
vim -c PlugInstall -c q -c q!
New-Item "$HOME/vimfiles/colors" -ItemType Directory -Force | Out-Null
Copy-Item -Path "$HOME/.vim/plugged/jellybeans.vim/colors/jellybeans.vim" -Destination "$HOME/vimfiles/colors/" -Force

Write-Host "== VS Code settings =="
New-Item "$env:APPDATA\Code\User" -ItemType Directory -Force | Out-Null
Copy-IfChanged "..\vscode\settings.json" "$env:APPDATA\Code\User\settings.json"
& "..\vscode\install-agents.ps1"

Write-Host "== VS Code extensions =="
if (Get-Command code -ErrorAction SilentlyContinue) {
    & "..\vscode\install.ps1"
    if ($LASTEXITCODE -ne 0) { Write-Host "[WARN] Some VS Code extensions failed to install (see above)." }
} else {
    Write-Host "'code' command not found. Run 'Shell Command: Install code command in PATH' from the VS Code command palette, then run ..\vscode\install.ps1."
}

Write-Host "`nDone. Restart your terminal, then run: claude"
