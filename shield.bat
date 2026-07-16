@echo off
:: Rocky Shield v3.0 — Windows CMD/PowerShell launcher
:: Place this file in a directory that's on your PATH
:: (or run it directly from its location)
::
:: Requires: Git for Windows (https://git-scm.com)
::   - Git Bash provides the bash interpreter needed to run rockyshield.sh

set "SHIELD_SCRIPT=%USERPROFILE%\.rocky-shield\rockyshield.sh"

if not exist "%SHIELD_SCRIPT%" (
    echo [Rocky Shield] Not installed.
    echo Run install.sh from Git Bash first:
    echo   bash install.sh
    exit /b 1
)

:: Find bash from Git for Windows
set "BASH="
for %%p in (
    "C:\Program Files\Git\bin\bash.exe"
    "C:\Program Files (x86)\Git\bin\bash.exe"
    "%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
) do (
    if exist %%p set "BASH=%%p"
)

if not defined BASH (
    :: Try PATH
    where bash >nul 2>&1 && set "BASH=bash"
)

if not defined BASH (
    echo [Rocky Shield] bash not found.
    echo Install Git for Windows: https://git-scm.com/download/win
    exit /b 1
)

%BASH% "%SHIELD_SCRIPT%" %*
