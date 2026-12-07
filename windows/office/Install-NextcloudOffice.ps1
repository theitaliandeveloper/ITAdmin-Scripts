#Requires -Version 5.1

# ===========================================
# Nextcloud Office Desktop Editors
# Silent installation script by Vichingo455
# ===========================================


$ErrorActionPreference = 'Stop'

# ==========================================
# Configuration
# ==========================================

$Owner = 'nextcloud-releases'
$Repository = 'Office-DesktopEditors'

$AppName = 'Nextcloud Office Desktop Editors'

$ApiUrl = "https://api.github.com/repos/$Owner/$Repository/releases/latest"

$InstallerArguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'

$TempDirectory = Join-Path $env:TEMP 'NextcloudOffice'
$LogFile = Join-Path $TempDirectory 'installation.log'

# ==========================================
# Initialization
# ==========================================

New-Item -ItemType Directory -Path $TempDirectory -Force |
    Out-Null

Start-Transcript -Path $LogFile -Append

try {
    Write-Host "=== $AppName deployment ==="

    # ==========================================
    # Get latest stable GitHub release
    # ==========================================

    Write-Host 'Checking GitHub for latest stable release...'

    $Release = Invoke-RestMethod `
        -Uri $ApiUrl `
        -Headers @{
            'User-Agent' = 'TacticalRMM-Nextcloud-Office'
            'Accept' = 'application/vnd.github+json'
        }

    if ($Release.draft -or $Release.prerelease) {
        throw 'GitHub returned a draft or prerelease.'
    }

    $Version = $Release.tag_name.TrimStart('v')

    Write-Host "Latest version: $Version"

    # ==========================================
    # Find Windows x64 installer
    # ==========================================

    $Assets = @(
        $Release.assets | Where-Object {
            $_.name -match '^Nextcloud-Office-DesktopEditors-.*-windows-x64\.exe$'
        }
    )

    if ($Assets.Count -eq 0) {
        throw 'No Windows x64 installer found.'
    }

    if ($Assets.Count -gt 1) {
        $Names = $Assets.name -join ', '

        throw "Multiple Windows x64 installers found: $Names"
    }

    $Asset = $Assets[0]

    Write-Host "Selected installer: $($Asset.name)"

    # ==========================================
    # Validate SHA256
    # ==========================================

    if ($Asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$') {
        throw 'Missing or invalid SHA256 digest.'
    }

    $Checksum = $Matches[1]

    # ==========================================
    # Detect installed version
    # ==========================================

    $UninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $Installed = Get-ItemProperty `
        -Path $UninstallKeys `
        -ErrorAction SilentlyContinue |
        Where-Object {
            $_.DisplayName -like '*Nextcloud*Office*'
        } |
        Select-Object -First 1

    if ($Installed) {
        Write-Host "Installed version: $($Installed.DisplayVersion)"

        if ($Installed.DisplayVersion -eq $Version) {
            Write-Host 'Already up to date.'
            exit 0
        }
    }
    else {
        Write-Host 'Application not detected. Performing fresh installation.'
    }

    # ==========================================
    # Download installer
    # ==========================================

    $InstallerPath = Join-Path $TempDirectory $Asset.name

    Write-Host 'Downloading installer...'

    Start-BitsTransfer `
    	-Source $Asset.browser_download_url `
    	-Destination $InstallerPath `
    	-DisplayName 'Downloading Nextcloud Office...' `
    	-Description "Nextcloud Office $Version" `
    	-Priority Foreground

    if (-not (Test-Path $InstallerPath)) {
        throw 'Installer download failed.'
    }

    # ==========================================
    # Verify SHA256
    # ==========================================

    Write-Host 'Verifying SHA256 checksum...'

    $ActualChecksum = (Get-FileHash `
        -Path $InstallerPath `
        -Algorithm SHA256).Hash

    if ($ActualChecksum -ne $Checksum) {
        throw 'SHA256 checksum verification failed!'
    }

    Write-Host 'Checksum verified successfully.'

    # ==========================================
    # Install / Upgrade
    # ==========================================

    Write-Host "Installing $AppName $Version..."

    $Process = Start-Process `
        -FilePath $InstallerPath `
        -ArgumentList $InstallerArguments `
        -Wait `
        -PassThru

    if ($Process.ExitCode -notin @(0, 1641, 3010)) {
        throw "Installer failed with exit code $($Process.ExitCode)."
    }

    if ($Process.ExitCode -in @(1641, 3010)) {
        Write-Warning 'Installation succeeded. A reboot is required.'
    }

    Write-Host "Successfully installed $AppName $Version."

    exit 0
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    exit 1
}
finally {
    if ($InstallerPath -and (Test-Path $InstallerPath)) {
        Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
    }

    Stop-Transcript
}
