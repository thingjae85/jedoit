@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0.."
if errorlevel 1 exit /b 1

rem Builds the iOS app on a GitHub-hosted Mac and uploads the IPA to GitHub Releases.
rem First time only: winget install GitHub.cli, then gh auth login

where gh >nul 2>nul
if errorlevel 1 (
  echo GitHub CLI ^(gh^) was not found. Install it, reopen the terminal, and sign in:
  echo   winget install GitHub.cli
  echo   gh auth login
  exit /b 1
)

set REPO=thingjae85/jedoit
set REF=%~1
if "%REF%"=="" set REF=main

echo Starting iOS build for %REF% ...
gh workflow run build-ios-ipa.yml --repo %REPO% --ref %REF%
if errorlevel 1 exit /b 1

rem Wait until the new run shows up in the list.
timeout /t 8 /nobreak >nul
for /f %%i in ('gh run list --repo %REPO% --workflow build-ios-ipa.yml --limit 1 --json databaseId --jq ".[0].databaseId"') do set RUN_ID=%%i

echo Watching the build. It usually takes 10-20 minutes.
gh run watch %RUN_ID% --repo %REPO% --exit-status
if errorlevel 1 (
  echo Build failed: https://github.com/%REPO%/actions/runs/%RUN_ID%
  exit /b 1
)

echo.
echo Done. Open this link in iPhone Safari and install it with SideStore:
echo   https://github.com/%REPO%/releases/latest/download/jeoduit.ipa
exit /b 0
