# Compile every cobol/*.cob into bin/ inside WSL.
#   .\scripts\build.ps1               # gcobol (default)
#   .\scripts\build.ps1 -GnuCOBOL     # GnuCOBOL cobc fallback
#   .\scripts\build.ps1 -Distro Other # override the WSL distro
# Success is decided by exit code only; compiler warnings (for example cobc's
# '_FORTIFY_SOURCE' redefined note) are shown but never treated as failure.
param(
    [switch]$GnuCOBOL,
    [string]$Distro = ""
)

. "$PSScriptRoot\common.ps1"

$sources = Get-ChildItem -Path (Join-Path $RepoRoot "cobol") -Filter "*.cob" | Sort-Object Name
if (-not $sources) {
    Write-Host "No COBOL sources found in cobol/."
    exit 1
}

New-Item -ItemType Directory -Force -Path (Join-Path $RepoRoot "bin") | Out-Null

if ($GnuCOBOL) {
    $compiler = "cobc"
    $flags = "-x -O2 -free -I cobol"
} else {
    $compiler = "gcobol"
    $flags = "-O3 -I cobol"
}

Write-Host "Building with $compiler in WSL distro '$Distro'"
$failed = 0
foreach ($src in $sources) {
    $name = $src.BaseName
    # 2>&1 inside bash so the full compiler output (stdout and stderr) is shown.
    $output = wsl -d $Distro --cd $RepoWsl -- bash -lc "$compiler $flags -o bin/$name cobol/$($src.Name) 2>&1"
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host "  OK    $($src.Name) -> bin/$name"
        if ($output) { $output | ForEach-Object { Write-Host "        $_" } }
    } else {
        $failed++
        Write-Host "  FAIL  $($src.Name) (exit $code)"
        $output | ForEach-Object { Write-Host "        $_" }
    }
}

if ($failed -gt 0) {
    Write-Host "Build failed: $failed of $($sources.Count) program(s)."
    exit 1
}
Write-Host "Build succeeded: $($sources.Count) program(s)."
exit 0
