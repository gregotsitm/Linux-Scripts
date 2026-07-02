<#
.SYNOPSIS
    Hardware-agnostic driver and firmware installation module via Windows Update API.

.DESCRIPTION
    This script dynamically updates system hardware during the OOBE phase.
    It utilizes the native Windows Update COM Object (Microsoft.Update.Session)
    to query the Microsoft Update Catalog directly, ensuring we bypass any local
    WSUS that might not have the needed drivers/firmware for older PCs.
#>

function Write-Log {
    param ([string]$Message, [string]$Path, [string]$Level = "INFO")
    $TimeStamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $LogMessage = "[$TimeStamp] [$Level] $Message"
    Write-Output $LogMessage
    if ($Path) {
        try {
            if (!(Test-Path (Split-Path $Path -Parent))) {
                New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent) | Out-Null
            }
            Add-Content -Path $Path -Value $LogMessage
        } catch {}
    }
}

try {
    $LogPath = "C:\ProgramData\IT_Setup\Logs\InstallDrivers.log"
    $RebootBehavior = "Suppress"
    $SearchCriteria = "IsInstalled=0 and Type='Driver'"

    Write-Log "Starting Driver Installation..." $LogPath

    # Ensure Windows Update Service is running before calling COM object
    Write-Log "Ensuring wuauserv service is active..." $LogPath
    Set-Service -Name wuauserv -StartupType Manual
    Start-Service -Name wuauserv -ErrorAction SilentlyContinue

    Write-Log "Initializing Windows Update Session..." $LogPath
    $Session = New-Object -ComObject Microsoft.Update.Session
    $Searcher = $Session.CreateUpdateSearcher()
    $Searcher.ServerSelection = 2
    $Searcher.IncludePotentiallySupersededUpdates = $true

    Write-Log "Searching for updates (This may take a long time)..." $LogPath
    $SearchResult = $Searcher.Search($SearchCriteria)

    if ($SearchResult.Updates.Count -eq 0) {
        Write-Log "No applicable updates found." $LogPath
        exit 0
    }

    $UpdatesToDownload = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $SearchResult.Updates) {
        if ($Update.EulaAccepted -eq $false) { $Update.AcceptEula() }
        $UpdatesToDownload.Add($Update) | Out-Null
    }

    Write-Log "Downloading $($UpdatesToDownload.Count) updates..." $LogPath
    $Downloader = $Session.CreateUpdateDownloader()
    $Downloader.Updates = $UpdatesToDownload
    $DownloadResult = $Downloader.Download()

    $UpdatesToInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $SearchResult.Updates) {
        if ($Update.IsDownloaded) { $UpdatesToInstall.Add($Update) | Out-Null }
    }

    if ($UpdatesToInstall.Count -gt 0) {
        Write-Log "Installing $($UpdatesToInstall.Count) updates..." $LogPath
        $Installer = $Session.CreateUpdateInstaller()
        $Installer.Updates = $UpdatesToInstall
        $Installer.ForceQuiet = $true
        $InstallResult = $Installer.Install()
        Write-Log "Installation finished. ResultCode: $($InstallResult.ResultCode)" $LogPath

        if ($InstallResult.RebootRequired) {
            if ($RebootBehavior -eq "Suppress") { exit 3010 }
        }
    }

    exit 0

} catch {
    $ErrorMsg = $_.Exception.Message
    Write-Log "Script failed: $ErrorMsg" $LogPath "ERROR"
    exit 1
}