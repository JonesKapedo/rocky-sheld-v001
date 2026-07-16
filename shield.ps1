# Rocky Shield v3.0 — PowerShell launcher
# 
# SETUP (add to your PowerShell profile):
#   Add-Content $PROFILE '. "C:\path\to\rocky-shield\shield.ps1"'
#
# Then use:
#   shield                   # full scan
#   shield quick             # quick scan
#   shield start             # start monitor
#   shield help              # all commands

function shield {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$args)

    $shieldScript = Join-Path $env:USERPROFILE ".rocky-shield\rockyshield.sh"

    if (-not (Test-Path $shieldScript)) {
        Write-Error "Rocky Shield not installed. Run install.sh from Git Bash first."
        return
    }

    # Find bash (Git for Windows)
    $bashPaths = @(
        "C:\Program Files\Git\bin\bash.exe",
        "C:\Program Files (x86)\Git\bin\bash.exe",
        "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
    )
    $bash = $null
    foreach ($p in $bashPaths) {
        if (Test-Path $p) { $bash = $p; break }
    }
    if (-not $bash) {
        $bash = (Get-Command bash -ErrorAction SilentlyContinue)?.Source
    }
    if (-not $bash) {
        Write-Error "bash not found. Install Git for Windows: https://git-scm.com/download/win"
        return
    }

    & $bash $shieldScript @args
}

Write-Host "Rocky Shield loaded. Type 'shield help' for commands." -ForegroundColor Cyan
