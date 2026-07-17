# -------------------------------------------------------
# Stratusphere Connector ID (CID) Key Agent — Uninstall
# -------------------------------------------------------
#Name: Stratusphere CID Key (Uninstall)
#description: Uninstalls the Stratusphere UX/FIT Connector ID (CID) Key agent
#tags: liquidware, stratusphere, cid, connector id, ux, uninstall, cleanup
#Type: utility
#Category: Monitoring & Diagnostics
#Version: 6.7.1.2
#DetectionRule: custom:if ((Test-Path "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe") -or (Test-Path "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe")) { exit 0 } else { exit 1 }

# The CID Key is an InstallAware self-extracting installer, so removal is done
# by re-running that SAME installer with /s REMOVE=TRUE. This script downloads
# the installer from GitHub to C:\temp, runs the silent uninstall, then deletes
# the installer from C:\temp.

$appName       = "Stratusphere CID Key (Uninstall)"
$repoBase      = "https://raw.githubusercontent.com/tomnguyen2k/FLEETCTRL-Automations/main"
$installerName = "install-connectorID-Key-6_7_1-2-winTrimmed.exe"
$url           = "$repoBase/Installers/$installerName"

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName
$logPath       = Join-Path $downloadDir "stratusphere-cid-uninstall.log"

$idcontrol64 = "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe"
$idcontrol32 = "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe"

function Test-CidInstalled {
    return (Test-Path $idcontrol64) -or (Test-Path $idcontrol32)
}

# Nothing to do if it isn't installed
if (-not (Test-CidInstalled)) {
    Write-Output "$appName is not installed — nothing to uninstall."
    exit 0
}

# Ensure C:\temp exists
if (-not (Test-Path -PathType Container $downloadDir)) {
    New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
}

try {
    Write-Output "Downloading $appName installer from $url to $installerPath"
    Invoke-WebRequest -Uri $url -OutFile $installerPath

    Write-Output "Uninstalling $appName (silent, REMOVE=TRUE)..."
    Start-Process -FilePath $installerPath `
        -ArgumentList "/s REMOVE=TRUE /l=`"$logPath`"" `
        -Wait -NoNewWindow

    # InstallAware uninstalls sometimes need a second pass to complete
    Start-Sleep -Seconds 5
    if (Test-CidInstalled) {
        Write-Output "Still detected after first pass — running uninstall again..."
        Start-Process -FilePath $installerPath `
            -ArgumentList "/s REMOVE=TRUE /l=`"$logPath`"" `
            -Wait -NoNewWindow
        Start-Sleep -Seconds 5
    }

    if (Test-CidInstalled) {
        Write-Output "WARNING: $appName still appears installed — check $logPath"
        exit 1
    } else {
        Write-Output "SUCCESS: $appName uninstalled."
    }
}
finally {
    # ---- Always remove the downloaded installer from C:\temp ----
    if (Test-Path $installerPath) {
        Remove-Item $installerPath -Force
        Write-Output "Cleaned up installer from $downloadDir"
    }
}
