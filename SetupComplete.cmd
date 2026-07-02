@echo off
:: ==============================================================================
:: NAME: SetupComplete.cmd
:: DESCRIPTION: The execution trigger and security sweeper for Zero-Touch Setup.
:: ==============================================================================

:: Define standardized log path
set LOG_DIR=C:\ProgramData\IT_Setup\Logs
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
set LOG_FILE=%LOG_DIR%\SetupComplete.log

echo [%DATE% %TIME%] [CMD] Initiating OOBE Master Setup Phase... > "%LOG_FILE%"

:: Launch Master Standalone Setup script via explicitly defined path
echo [%DATE% %TIME%] [CMD] Handing over execution to PowerShell framework... >> "%LOG_FILE%"
PowerShell.exe -NoProfile -ExecutionPolicy Bypass -Command "& 'C:\IT_Setup\Scripts\Master-StandaloneSetup.ps1'; exit $LASTEXITCODE" >> "%LOG_FILE%" 2>&1

:: Capture the absolute exit code
set PS_EXIT_CODE=%ERRORLEVEL%

:: Evaluate the return value strictly
if %PS_EXIT_CODE% NEQ 0 (
    echo [%DATE% %TIME%] [CMD] FATAL ERROR: PowerShell script failed with code %PS_EXIT_CODE%. >> "%LOG_FILE%"
) else (
    echo [%DATE% %TIME%] [CMD] SUCCESS: Script executed without terminating errors. >> "%LOG_FILE%"
)

:: Clean up leftover folders like Windows.old
if exist "C:\Windows.old" (
    echo [%DATE% %TIME%] [CMD] Removing Windows.old... >> "%LOG_FILE%"
    takeown /F "C:\Windows.old" /A /R /D Y >nul 2>&1
    icacls "C:\Windows.old" /grant *S-1-5-32-544:F /T /C /Q >nul 2>&1
    rmdir /s /q "C:\Windows.old"
)

:: CRITICAL SECURITY STEP: Purge the IT_Setup folder to remove plaintext passwords and installers
echo [%DATE% %TIME%] [CMD] Purging temporary deployment repository (C:\IT_Setup)... >> "%LOG_FILE%"
cd /d %SystemDrive%\
rmdir /s /q "C:\IT_Setup"

:: Clean up the Windows Setup scripts folder as well
rmdir /s /q "%~dp0"

:: Exit with the exact code received from PowerShell to inform the parent OS process
exit /b %PS_EXIT_CODE%