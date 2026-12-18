# Install GitHub Copilot CLI (`copilot`) with npm, plus Node.js if needed (Windows)
# Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File .\install.ps1          # Node.js (only if missing) + Copilot CLI (only if not installed)
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 -Help    # show usage
# - Node.js 22+ (required by @github/copilot): latest LTS zip from nodejs.org into ~\.local\opt (no admin),
#   SHA-256 checked, only if no node is found (including an MSI / winget install). An older node only errors.
#   Layout: ~\.local\opt\node-<ver>-<platform>, junction ~\.local\opt\node (added to the user PATH).
# - Copilot CLI: npm install -g --prefix ~\.local\opt\npm-global @github/copilot (no admin);
#   ~\.local\opt\npm-global is added to the user PATH.
# Shares ~\.local\opt\node and ~\.local\opt\npm-global with claude\install.ps1.
[CmdletBinding()]
param([switch]$Help)
$ErrorActionPreference = 'Stop'

if ($Help) {
    @'
Usage: powershell -ExecutionPolicy Bypass -File .\install.ps1 [-Help]

  (no option)  install Node.js 22+ (only if missing) and GitHub Copilot CLI (only if not installed)
  -Help        show this help

Upgrade the CLI later with: copilot update  (or:
  npm install -g --prefix "$HOME\.local\opt\npm-global" @github/copilot@latest)
'@ | Write-Host
    exit 0
}

$nodeMinMajor = 22
$optDir = Join-Path $HOME '.local\opt'
$nodeHome = Join-Path $optDir 'node'
$npmPrefix = Join-Path $optDir 'npm-global'

# Find node.exe: this session's PATH, then the persisted Machine / User PATH, then the MSI default folder
function Find-Node {
    $cmd = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Path }
    $dirs = @(([Environment]::GetEnvironmentVariable('Path', 'Machine'),
               [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';' -split ';') +
            (Join-Path $env:ProgramFiles 'nodejs') + $nodeHome
    foreach ($d in $dirs) {
        try {
            $d = [Environment]::ExpandEnvironmentVariables($d).Trim('"')
            if (-not $d) { continue }
            $exe = [System.IO.Path]::Combine($d, 'node.exe')
            if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
        } catch { continue }  # malformed PATH entry
    }
    return $null
}

# Add $Dir to the user PATH via the registry, keeping REG_EXPAND_SZ and unexpanded %VARS%
function Add-UserPath([string]$Dir) {
    # Compare expanded paths, so an entry written as %USERPROFILE%\... also matches
    $norm = { [Environment]::ExpandEnvironmentVariables("$($args[0])").Trim('"').TrimEnd('\') }
    $target = & $norm $Dir
    $userPath = (Get-Item 'HKCU:\Environment').GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $entries = @($userPath -split ';' | Where-Object { $_ })
    if (-not ($entries | Where-Object { (& $norm $_) -ieq $target })) {
        Set-ItemProperty 'HKCU:\Environment' -Name Path -Value (($entries + $Dir) -join ';') -Type ExpandString
        # Tell running programs (e.g. Explorer) that the environment changed
        if (-not ('CopilotInstall.NativeMethods' -as [type])) {
            Add-Type -Namespace CopilotInstall -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam,
    uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
        }
        $result = [UIntPtr]::Zero
        [CopilotInstall.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero,
            'Environment', 2, 5000, [ref]$result) | Out-Null
        Write-Host "updated: user PATH  (+ $Dir; open a new terminal to use it)"
    }
    if (-not (@($env:Path -split ';' | ForEach-Object { & $norm $_ }) -icontains $target)) {
        $env:Path = "$env:Path;$Dir"
    }
}

# Install-Node: returns the path of a usable node.exe (22+), installing the LTS zip if no node is found
function Install-Node {
    Write-Host "== Node.js (for GitHub Copilot CLI) =="
    $nodeExe = Find-Node
    if ($nodeExe) {
        $nodeVer = $null
        try { $nodeVer = "$(& $nodeExe --version | Select-Object -First 1)".Trim() } catch { }
        if ($nodeVer -match '^v(\d+)\.' -and [int]$Matches[1] -ge $nodeMinMajor) {
            Write-Host "already installed: node $nodeVer  ($nodeExe)"
            # Restore the PATH entry if this node is ours but its user PATH entry is gone
            if ((Split-Path $nodeExe) -ieq $nodeHome) { Add-UserPath $nodeHome }
            return $nodeExe
        }
        # Not replaced automatically: a machine-wide node (MSI) comes before the user PATH,
        # so another copy under ~\.local\opt would not take effect.
        throw ("node $(if ($nodeVer) { $nodeVer } else { '(unknown version)' }) at $nodeExe is older than " +
            "v$nodeMinMajor, which GitHub Copilot CLI needs. " +
            "Upgrade it (e.g. 'winget upgrade OpenJS.NodeJS.LTS' or the installer from nodejs.org) and re-run.")
    }

    $platform = switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'win-x64' }
        'ARM64' { 'win-arm64' }
        default { $null }
    }
    if (-not $platform) { throw "$($env:PROCESSOR_ARCHITECTURE) is not supported by the Node.js install." }

    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ([System.IO.Path]::GetRandomFileName())
    New-Item $tmp -ItemType Directory -Force | Out-Null
    # Progress bars make Invoke-WebRequest / Expand-Archive very slow on Windows PowerShell 5.1
    $savedProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        # Assign first: Windows PowerShell 5.1 sends a JSON array down the pipeline as one object
        $index = Invoke-RestMethod https://nodejs.org/dist/index.json
        $release = $index |
            Where-Object { $_.lts -and $_.files -contains "$platform-zip" } |
            Select-Object -First 1
        if (-not $release) { throw "could not determine the Node.js LTS version" }
        $ver = $release.version
        $name = "node-$ver-$platform"
        $zip = Join-Path $tmp "$name.zip"
        Invoke-WebRequest "https://nodejs.org/dist/$ver/$name.zip" -OutFile $zip -UseBasicParsing
        $sums = (Invoke-WebRequest "https://nodejs.org/dist/$ver/SHASUMS256.txt" -UseBasicParsing).Content
        $expected = ($sums -split "`n" | Where-Object { $_ -match "^([0-9a-f]{64})\s+$([regex]::Escape("$name.zip"))\s*$" } |
            Select-Object -First 1) -replace '\s.*$', ''
        if (-not $expected -or (Get-FileHash $zip -Algorithm SHA256).Hash -ine $expected) {
            throw "checksum mismatch for $name.zip"
        }
        New-Item $optDir -ItemType Directory -Force | Out-Null
        Expand-Archive $zip -DestinationPath $optDir -Force
        # Junction (no admin needed) so the PATH entry survives version upgrades
        # Get-Item -Force also finds a broken junction (Test-Path returns False for it on PS 5.1).
        # DirectoryInfo.Delete() removes only the junction, not its target.
        $oldLink = Get-Item -LiteralPath $nodeHome -Force -ErrorAction SilentlyContinue
        if ($oldLink) { $oldLink.Delete() }
        New-Item $nodeHome -ItemType Junction -Value (Join-Path $optDir $name) | Out-Null
        Add-UserPath $nodeHome
        Write-Host "installed: node $ver  ($(Join-Path $optDir $name))"
        return (Join-Path $nodeHome 'node.exe')
    } finally {
        $ProgressPreference = $savedProgress
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "== GitHub Copilot CLI =="
$copilot = Get-Command copilot -ErrorAction SilentlyContinue | Select-Object -First 1
$localCopilot = Join-Path $npmPrefix 'copilot.cmd'
if ($copilot) {
    Write-Host "already installed: copilot  ($($copilot.Source))"
    Write-Host "  upgrade: copilot update"
} elseif (Test-Path -LiteralPath $localCopilot -PathType Leaf) {
    # Installed by this script earlier, but its user PATH entry is gone: restore it
    Add-UserPath $npmPrefix
    Write-Host "already installed: copilot  ($localCopilot)"
} else {
    $nodeExe = Install-Node
    # npm.cmd runs the node.exe next to it, so it also works when node is not on this session's PATH
    $npm = Join-Path (Split-Path $nodeExe) 'npm.cmd'
    if (-not (Test-Path -LiteralPath $npm -PathType Leaf)) {
        $npm = (Get-Command npm.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Path
    }
    if (-not $npm) { throw "npm not found; install Node.js $nodeMinMajor+ and re-run." }

    # The package's install scripts must run even if .npmrc disables them (ignore-scripts=true)
    $savedIgnore = $env:npm_config_ignore_scripts
    $env:npm_config_ignore_scripts = 'false'
    try {
        & $npm install -g --prefix $npmPrefix '@github/copilot'
        if ($LASTEXITCODE -ne 0) { throw "failed to install @github/copilot" }
    } finally {
        $env:npm_config_ignore_scripts = $savedIgnore
    }
    Add-UserPath $npmPrefix
    Write-Host "installed: copilot  ($localCopilot)"
}

Write-Host "Done. Open a new terminal, run 'copilot' and sign in with /login."
