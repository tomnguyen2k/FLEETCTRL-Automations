# -------------------------------------------------------
# Stratusphere Connector ID (CID) Key Agent — Install/Uninstall/Detect
# -------------------------------------------------------
#Name: Stratusphere CID Key (Install)
#description: Installs and registers the Stratusphere UX/FIT Connector ID (CID) Key agent with your Stratusphere Hub
#tags: liquidware, stratusphere, cid, connector id, ux, monitoring
#Type: app
#Category: Monitoring & Diagnostics
#Version: 6.7.1.2
#Uninstall: Re-run with --uninstall (runs installer with /s REMOVE=TRUE)
#DetectionRule: custom:if ((Test-Path "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe") -or (Test-Path "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe")) { exit 0 } else { exit 1 }

# Downloads the CID Key installer from GitHub to C:\temp, installs it
# silently, then removes the installer from C:\temp.
#
# Set $repoBase to point at YOUR GitHub repo's raw content root. For a repo
# hosting the file at  Installers/install-connectorID-Key-6_7_1-2-winTrimmed.exe
# the raw URL pattern is:
#   https://raw.githubusercontent.com/<owner>/<repo>/<branch>/Installers/install-connectorID-Key-6_7_1-2-winTrimmed.exe
# (For a private repo, use FleetCTRL's PAT or an authenticated download.)

$appName       = "Stratusphere CID Key (Install)"
$repoBase      = "https://raw.githubusercontent.com/tomnguyen2k/FLEETCTRL-Automations/main"
$installerName = "install-connectorID-Key-6_7_1-2-winTrimmed.exe"
$url           = "$repoBase/Installers/$installerName"

$hubAddress    = ""   # optional: e.g. "hub.yourdomain.com" (skip if already baked into the installer)
$machineGroup  = ""   # optional: MACHINEGROUP value to assign
$userGroup     = ""   # optional: USERGROUP value to assign

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName

$idcontrol64 = "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe"
$idcontrol32 = "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe"

function Get-IdControlPath {
    if (Test-Path $idcontrol64) { return $idcontrol64 }
    if (Test-Path $idcontrol32) { return $idcontrol32 }
    return $null
}

# Ensure C:\temp exists
if (-not (Test-Path -PathType Container $downloadDir)) {
    New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
}

# ---- Uninstall mode: FleetCTRL re-runs this script with --uninstall for Remove ----
if ($args -contains '--uninstall') {
    Write-Output "Uninstalling $appName..."
    try {
        Write-Output "Downloading installer from $url to $installerPath"
        Invoke-WebRequest -Uri $url -OutFile $installerPath
        Start-Process -FilePath $installerPath `
            -ArgumentList "/s REMOVE=TRUE /l=`"$downloadDir\stratusphere-cid-uninstall.log`"" `
            -Wait -NoNewWindow
        Write-Output "SUCCESS: $appName uninstall command issued"
    }
    finally {
        if (Test-Path $installerPath) {
            Remove-Item $installerPath -Force
            Write-Output "Cleaned up installer from $downloadDir"
        }
    }
    exit 0
}

# ---- Install ----
try {
    Write-Output "Downloading $appName installer from $url to $installerPath"
    Invoke-WebRequest -Uri $url -OutFile $installerPath

    $installArgs = "/s"
    if ($hubAddress)   { $installArgs += " HUBADDRESS=$hubAddress" }
    if ($machineGroup) { $installArgs += " MACHINEGROUP=$machineGroup" }
    if ($userGroup)    { $installArgs += " USERGROUP=$userGroup" }
    $installArgs += " /l=`"$downloadDir\stratusphere-cid-install.log`""

    Write-Output "Installing $appName with args: $installArgs"
    Start-Process -FilePath $installerPath -ArgumentList $installArgs -Wait -NoNewWindow

    Start-Sleep -Seconds 5
    $idcontrol = Get-IdControlPath
    if ($idcontrol) {
        Write-Output "SUCCESS: $appName installed. Forcing initial callback to Hub..."
        Start-Process -FilePath $idcontrol -ArgumentList "callback" -Wait -NoNewWindow
    } else {
        Write-Output "WARNING: idcontrol.exe not found after install — check $downloadDir\stratusphere-cid-install.log"
        exit 1
    }
}
finally {
    # ---- Always remove the downloaded installer from C:\temp ----
    if (Test-Path $installerPath) {
        Remove-Item $installerPath -Force
        Write-Output "Cleaned up installer from $downloadDir"
    }
}
