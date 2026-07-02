<#
.SYNOPSIS
    Master script for Standalone Unmanaged Device Setup.
.NOTES
    Author:      Gregory
    Version:     1.9
    Institution: Tel-Hai University
    Context:     Standalone / Unmanaged Environment
#>

$ErrorActionPreference = "Continue"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$LogPath = "C:\ProgramData\IT_Setup\Logs\MasterStandaloneSetup.log"

function Write-MasterLog {
    param (
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet("INFO","WARNING","ERROR")][string]$Severity = "INFO"
    )
    $TimeStamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $LogMessage = "[$TimeStamp] [$Severity] $Message"
    Write-Output $LogMessage
    try {
        $LogDir = Split-Path $LogPath -Parent
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force -Path $LogDir | Out-Null }
        Add-Content -Path $LogPath -Value $LogMessage -ErrorAction SilentlyContinue
    } catch {}
}

Write-MasterLog "--- Starting Secure Master Standalone Setup ---"

$LocalUser = "Telhai"
# Temporary cleartext password for AutoUnattend transition phase
$LocalPass = "Telhai2026"
$AppsDir = Join-Path (Split-Path $ScriptDir -Parent) "Apps"

# 1. Environment & User Creation
Write-MasterLog "Verifying local user..."
try {
    if (-not (Get-LocalUser -Name $LocalUser -ErrorAction SilentlyContinue)) {
        $SecurePass = ConvertTo-SecureString $LocalPass -AsPlainText -Force
        New-LocalUser -Name $LocalUser -Password $SecurePass -FullName "Local Admin" | Out-Null
        Add-LocalGroupMember -Group "Administrators" -Member $LocalUser | Out-Null
        Write-MasterLog "Local user $LocalUser created successfully."
    }
} catch {
    Write-MasterLog "Failed to create local user: $($_.Exception.Message)" "ERROR"
}

# Helper: Network Awaiter (Resolves Race Conditions post-driver install)
function Wait-NetworkConnectivity {
    Write-MasterLog "Waiting for network adapter to initialize..."
    $MaxRetries = 30
    $RetryCount = 0
    $IsConnected = $false

    while ($RetryCount -lt $MaxRetries -and -not $IsConnected) {
        if (Test-Connection -ComputerName "8.8.8.8" -Count 1 -Quiet -ErrorAction SilentlyContinue) {
            $IsConnected = $true
            Write-MasterLog "Network connection confirmed."
        } else {
            Start-Sleep -Seconds 2
            $RetryCount++
        }
    }

    if (-not $IsConnected) {
        Write-MasterLog "Network connection timed out. Activations might fail." "WARNING"
    }
}

# 2. Application Installation Function
function Install-Application {
    param ([string]$Name, [string]$Path, [string]$Arguments)

    $ValidationPath = $Path
    if ($Path -eq "msiexec.exe") {
        $ValidationPath = ($Arguments -split '"')[1]
    }

    if (-not (Test-Path $ValidationPath)) {
        Write-MasterLog "Installer for $Name not found at $ValidationPath" "WARNING"
        return
    }

    Write-MasterLog "Installing $Name..."
    try {
        $Process = Start-Process -FilePath $Path -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
        $ExitCode = $Process.ExitCode

        if ($ExitCode -in @(0, 1641, 3010)) {
            Write-MasterLog "$Name installed successfully (Exit Code: $ExitCode)."
        } else {
            Write-MasterLog "$Name installation failed with Exit Code: $ExitCode" "ERROR"
        }
    } catch {
        Write-MasterLog "Critical failure during $Name installation: $($_.Exception.Message)" "ERROR"
    }
}

# 3. Drivers and Core Software
$InstallerScript = Join-Path $ScriptDir "Install-Drivers.ps1"
if (Test-Path $InstallerScript) {
    try {
        & $InstallerScript
        Write-MasterLog "Triggering Hardware Rescan (PnP Manager) for child devices..."
        # Force Windows to evaluate newly installed base drivers and detect child devices
        pnputil.exe /scan-devices | Out-Null

        Write-MasterLog "Pausing to allow PnP Manager to settle drivers..."
        Start-Sleep -Seconds 10
        Wait-NetworkConnectivity
    }
    catch { Write-MasterLog "Driver installation script failed." "ERROR" }
}

$SoftwareList = @(
    @{ Name = "Google Chrome"; Path = "msiexec.exe"; Args = "/i `"$AppsDir\Chrome\googlechromestandaloneenterprise64.msi`" /qn /norestart" },
    @{ Name = "7-Zip"; Path = "msiexec.exe"; Args = "/i `"$AppsDir\7Zip\7z2401-x64.msi`" /qn /norestart" },
    @{ Name = "Zoom"; Path = "msiexec.exe"; Args = "/i `"$AppsDir\Zoom\ZoomInstallerFull.msi`" /qn /norestart" },
    @{ Name = "VLC Media Player"; Path = "$AppsDir\VLC\vlc-win64.exe"; Args = "/L=1033 /S" },
    @{ Name = "Adobe Reader"; Path = "$AppsDir\Adobe\AcroRdrDCx64.exe"; Args = "/sAll /rs /msi EULA_ACCEPT=YES" },
    @{ Name = "Omnissa Horizon Client"; Path = "$AppsDir\Horizon\VMware-Horizon-Client-x86_64.exe"; Args = "/silent /norestart" }
)

foreach ($App in $SoftwareList) { Install-Application -Name $App.Name -Path $App.Path -Arguments $App.Args }

# 4. ESET & Office
$EsetInstaller = "$AppsDir\ESET\ees_nt64.msi"
$EsetKeyFile = "$AppsDir\ESET\EsetKey.txt"
if ((Test-Path $EsetInstaller) -and (Test-Path $EsetKeyFile)) {
    $EsetKey = (Get-Content -Path $EsetKeyFile -Raw).Trim() -replace '[^a-zA-Z0-9-]', ''
    try {
        Write-MasterLog "Installing ESET Endpoint Security..."
        $EsetArgs = @("/i", "`"$EsetInstaller`"", "/qn", "/norestart", "ACTIVATION_DATA=`"key:$EsetKey`"")
        $EsetProcess = Start-Process -FilePath "msiexec.exe" -ArgumentList $EsetArgs -Wait -PassThru -NoNewWindow
        Write-MasterLog "ESET exit code: $($EsetProcess.ExitCode)"
    } catch {
        Write-MasterLog "ESET installation failed: $($_.Exception.Message)" "ERROR"
    }
}

$OfficeSetup = "$AppsDir\Office365\setup.exe"
$OfficeConfig = "$AppsDir\Office365\install.xml"
if ((Test-Path $OfficeSetup) -and (Test-Path $OfficeConfig)) {
    Install-Application -Name "Office 365" -Path $OfficeSetup -Arguments "/configure `"$OfficeConfig`""
}

# 4.5 Copy TeamViewer QuickSupport
# Ensure the folder on the USB/Disk is named "TeamViewer" and the file is "TeamViewerQS.exe"
$TvSourcePath = "$AppsDir\TeamViewer\TeamViewerQS.exe"
$TvDestPath = "C:\Users\Public\Desktop\TeamViewerQS.exe"

Write-MasterLog "Copying TeamViewer QuickSupport..."
try {
    if (Test-Path $TvSourcePath) {
        # -Force ensures we overwrite if an older version already exists on the machine
        # -ErrorAction Stop ensures that if the copy fails (e.g. permission issue), it triggers the Catch block
        Copy-Item -Path $TvSourcePath -Destination $TvDestPath -Force -ErrorAction Stop
        Write-MasterLog "TeamViewerQS successfully copied to Public Desktop."
    } else {
        Write-MasterLog "TeamViewerQS executable not found at $TvSourcePath" "WARNING"
    }
} catch {
    Write-MasterLog "Failed to copy TeamViewerQS: $($_.Exception.Message)" "ERROR"
}

# 5. System Policies, UI, and Default User Settings

# 5.1 System-wide Policies
Write-MasterLog "Applying System-Wide Policies..."
try {
    $DshPolicyPath = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"
    if (-not (Test-Path $DshPolicyPath)) { New-Item -Path $DshPolicyPath -Force | Out-Null }
    Set-ItemProperty -Path $DshPolicyPath -Name "AllowNewsAndInterests" -Value 0 -Type DWord
    Write-MasterLog "System-wide Widgets disabled."
} catch {
    Write-MasterLog "Failed to disable Widgets policy." "ERROR"
}

# 5.2 Default User Settings via RunOnce
Write-MasterLog "Applying Default User UI tweaks (RunOnce method)..."
try {
    $RegLoaded = $false
    & reg load HKLM\DefUser C:\Users\Default\NTUSER.DAT | Out-Null
    if ($LASTEXITCODE -eq 0) { $RegLoaded = $true }

    if ($RegLoaded) {
        $Paths = @(
            "HKLM:\DefUser\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced",
            "HKLM:\DefUser\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel",
            "HKLM:\DefUser\Keyboard Layout\Preload",
            "HKLM:\DefUser\Keyboard Layout\Substitutes",
            "HKLM:\DefUser\Software\Microsoft\Windows\CurrentVersion\RunOnce"
        )
        foreach ($P in $Paths) { if (-not (Test-Path $P)) { New-Item -Path $P -Force -ErrorAction SilentlyContinue | Out-Null } }

        Set-ItemProperty -Path $Paths[0] -Name "TaskbarAl" -Value 0 -Type DWord
        Set-ItemProperty -Path $Paths[0] -Name "ShowTaskViewButton" -Value 0 -Type DWord
        Set-ItemProperty -Path $Paths[1] -Name "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" -Value 0 -Type DWord

        Set-ItemProperty -Path $Paths[2] -Name "1" -Value "00000409" -Type String
        Set-ItemProperty -Path $Paths[2] -Name "2" -Value "0000040d" -Type String
        Set-ItemProperty -Path $Paths[3] -Name "0002040d" -Value "0000040d" -Type String
        if (Get-ItemProperty -Path $Paths[2] -Name "3" -ErrorAction SilentlyContinue) { Remove-ItemProperty -Path $Paths[2] -Name "3" }

        $SearchBoxFixCommand = 'reg.exe add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v SearchboxTaskbarMode /t REG_DWORD /d 1 /f'
        Set-ItemProperty -Path $Paths[4] -Name "FixSearchBoxIcon" -Value $SearchBoxFixCommand -Type String
        Write-MasterLog "RunOnce configured to set Searchbox as Icon."
    }
} catch {
    Write-MasterLog "Failed to modify UI policies/Default User registry." "ERROR"
} finally {
    if ($RegLoaded) {
        [gc]::Collect(); [gc]::WaitForPendingFinalizers()
        $RetryCount = 0; $Unloaded = $false
        while ($RetryCount -lt 5 -and -not $Unloaded) {
            Start-Sleep -Seconds 2
            & reg unload HKLM\DefUser 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) { $Unloaded = $true } else { $RetryCount++ }
        }
        if (-not $Unloaded) { Write-MasterLog "CRITICAL: Could not unload HKLM\DefUser. Profile locked." "WARNING" }
    }
}

# 5.3 Taskbar Layout
try {
    $BaseLinkPath = "%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs"
    $LayoutPath = "C:\Users\Default\AppData\Local\Microsoft\Windows\Shell"
    if (-not (Test-Path $LayoutPath)) { New-Item -Path $LayoutPath -ItemType Directory -Force | Out-Null }
    $TaskbarLayoutXML = @"
<?xml version="1.0" encoding="utf-8"?>
<LayoutModificationTemplate xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1" xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification">
  <CustomTaskbarLayoutCollection PinListPlacement="Replace">
    <defaultlayout:TaskbarLayout>
      <taskbar:TaskbarPinList>
        <taskbar:DesktopApp DesktopApplicationLinkPath="$BaseLinkPath\Google Chrome.lnk" />
        <taskbar:DesktopApp DesktopApplicationLinkPath="$BaseLinkPath\Outlook.lnk" />
        <taskbar:UWA AppUserModelID="MSTeams_8wekyb3d8bbwe!MSTeams" />
        <taskbar:DesktopApp DesktopApplicationLinkPath="$BaseLinkPath\Word.lnk" />
        <taskbar:DesktopApp DesktopApplicationLinkPath="$BaseLinkPath\Excel.lnk" />
        <taskbar:DesktopApp DesktopApplicationLinkPath="$BaseLinkPath\PowerPoint.lnk" />
        <taskbar:UWA AppUserModelID="Microsoft.ScreenSketch_8wekyb3d8bbwe!App" />
      </taskbar:TaskbarPinList>
    </defaultlayout:TaskbarLayout>
  </CustomTaskbarLayoutCollection>
</LayoutModificationTemplate>
"@
    $TaskbarLayoutXML | Out-File -FilePath "$LayoutPath\LayoutModification.xml" -Encoding UTF8 -Force
} catch { Write-MasterLog "Failed to apply Taskbar XML." "ERROR" }

# 6. OEM Windows Activation
Write-MasterLog "Attempting OEM Windows Activation from BIOS..."
try {
    $OemKey = (Get-CimInstance -Query "Select * from SoftwareLicensingService").OA3xOriginalProductKey
    if ([string]::IsNullOrWhiteSpace($OemKey)) {
        Write-MasterLog "No OEM key found in BIOS. Device requires manual activation." "WARNING"
    } else {
        Write-MasterLog "OEM key discovered. Applying key..."
        Start-Process -FilePath "cscript.exe" -ArgumentList "//B C:\Windows\System32\slmgr.vbs /ipk $OemKey" -Wait -NoNewWindow
        Write-MasterLog "Key applied. Activating against Microsoft servers..."
        Start-Process -FilePath "cscript.exe" -ArgumentList "//B C:\Windows\System32\slmgr.vbs /ato" -Wait -NoNewWindow
        Write-MasterLog "Activation process sent."
    }
} catch {
    Write-MasterLog "Failed to process OEM activation." "ERROR"
}

# 7. Security & Autologon Configuration
Write-MasterLog "Configuring Permanent Autologon for local user..."
$WinLogonPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
try {
    Set-ItemProperty -Path $WinLogonPath -Name "AutoAdminLogon" -Value "1" -Type String
    Set-ItemProperty -Path $WinLogonPath -Name "DefaultUserName" -Value $LocalUser -Type String
    Set-ItemProperty -Path $WinLogonPath -Name "DefaultPassword" -Value $LocalPass -Type String
    Write-MasterLog "Autologon set explicitly for $LocalUser."
} catch {
    Write-MasterLog "Failed to write Autologon keys: $($_.Exception.Message)" "ERROR"
}

Write-MasterLog "Master Setup PowerShell Phase Complete. Passing control to CMD."