# Shared settings for GPT1959 scripts. Dot-source this from every script:
#   param([string]$Distro = "")
#   . "$PSScriptRoot\common.ps1"
# Every WSL call must use: wsl -d $Distro ...  (never the default distro).

# Default WSL distro, unless the calling script's -Distro parameter set it.
if (-not $Distro) { $Distro = "Ubuntu-26.04" }

# Repo root on Windows (parent of scripts/).
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

# Convert a Windows path (e.g. C:\Users\x\repo) to its WSL mount path
# (/mnt/c/Users/x/repo). Done locally so it works for any drive letter.
function ConvertTo-WslPath([string]$WinPath) {
    $full = [System.IO.Path]::GetFullPath($WinPath)
    if ($full -match '^([A-Za-z]):\\?(.*)$') {
        $drive = $Matches[1].ToLower()
        $rest = $Matches[2] -replace '\\', '/'
        return ("/mnt/$drive/$rest").TrimEnd('/')
    }
    return ($full -replace '\\', '/')
}

$RepoWsl = ConvertTo-WslPath $RepoRoot

# Python venv inside the distro (holds torch, numpy, pytest, hypothesis).
$VenvPath = "~/gpt1959-venv"
$VenvPython = "$VenvPath/bin/python"

# Run a bash command line inside the distro, in the repo directory.
# Output streams straight to the console; returns the WSL exit code.
function Invoke-Wsl([string]$Command) {
    wsl -d $Distro --cd $RepoWsl -- bash -lc $Command
    return $LASTEXITCODE
}
