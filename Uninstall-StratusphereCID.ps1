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
#
# DEBUG LOGGING: a full transcript + event log of every step and exit code is
# written to  C:\temp\StratusphereCID-Logs\  and is kept after the run so you
# can inspect a failed removal or send it to Liquidware.

$appName       = "Stratusphere CID Key (Uninstall)"
$installerName = "install-connectorID-Key-6_7_1-2-winTrimmed.exe"

# ---- Installer hosted in external blob storage (larger than GitHub's limits) ----
# Must match the location used by the install script.
# Azure Blob:  https://<account>.blob.core.windows.net/<container>  (add SAS token if private)
# Amazon S3:   https://<bucket>.s3.<region>.amazonaws.com           (public or presigned URL)
$blobBaseUrl   = "https://tomnstorage1.blob.core.windows.net/installers"
$sasToken      = "?sp=r&st=2026-07-17T16:26:38Z&se=2035-07-18T00:41:38Z&spr=https&sv=2026-02-06&sr=b&sig=8nXbJbZ8tV0U6ulK6onN8ov%2Bs2810LLdbDT0u2NpRJc%3D"
$url           = "$blobBaseUrl/$installerName$sasToken"

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName

# ---- Persistent log location (survives installer cleanup) ----
$logDir        = "C:\temp\StratusphereCID-Logs"
if (-not (Test-Path -PathType Container $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$stamp         = Get-Date -Format "yyyyMMdd-HHmmss"
$transcriptLog = Join-Path $logDir "uninstall-transcript-$stamp.log"
$eventLog      = Join-Path $logDir "uninstall-events-$stamp.log"
$installerLog  = Join-Path $logDir "uninstall-msi-$stamp.log"

$idcontrolPaths = @(
    "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe",
    "C:\Program Files\Liquidware\Connector ID\idcontrol.exe",
    "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe"
)

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Output $line
    Add-Content -Path $eventLog -Value $line
}

function Test-CidInstalled {
    foreach ($p in $idcontrolPaths) { if (Test-Path $p) { return $true } }
    return $false
}

function Get-Installer {
    # Downloads a (potentially large) file. Prefers BITS, falls back to Invoke-WebRequest.
    param([string]$Source, [string]$Dest)
    try {
        Import-Module BitsTransfer -ErrorAction Stop
        Write-Log "Downloading via BITS: $Source"
        Start-BitsTransfer -Source $Source -Destination $Dest -ErrorAction Stop
    } catch {
        Write-Log "BITS unavailable/failed ($($_.Exception.Message)); falling back to Invoke-WebRequest." "WARN"
        Invoke-WebRequest -Uri $Source -OutFile $Dest
    }
}

Start-Transcript -Path $transcriptLog -Force | Out-Null
try {
    Write-Log "===== $appName started ====="
    Write-Log "Computer      : $env:COMPUTERNAME"
    Write-Log "User context  : $(whoami)"
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Log "Elevated admin: $isAdmin"

    if (-not (Test-CidInstalled)) {
        Write-Log "$appName is not installed — nothing to uninstall."
        Write-Log "===== Finished (no-op) ====="
        exit 0
    }

    Write-Log "Existing CID services before removal:"
    Get-Service | Where-Object { $_.DisplayName -match "Connector ID|Liquidware" } |
        ForEach-Object { Write-Log ("Service: {0} = {1}" -f $_.Name, $_.Status) }

    if (-not (Test-Path -PathType Container $downloadDir)) {
        New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
    }

    Write-Log "Downloading installer from $url"
    Get-Installer -Source $url -Dest $installerPath
    Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"

    Write-Log "Uninstalling (silent, REMOVE=TRUE)..."
    $p1 = Start-Process -FilePath $installerPath `
        -ArgumentList "/s REMOVE=TRUE /l=`"$installerLog`"" `
        -Wait -NoNewWindow -PassThru
    Write-Log "Uninstaller exit code (pass 1): $($p1.ExitCode)"

    Start-Sleep -Seconds 5
    if (Test-CidInstalled) {
        Write-Log "Still detected after pass 1 — running uninstall again..." "WARN"
        $p2 = Start-Process -FilePath $installerPath `
            -ArgumentList "/s REMOVE=TRUE /l=`"$installerLog`"" `
            -Wait -NoNewWindow -PassThru
        Write-Log "Uninstaller exit code (pass 2): $($p2.ExitCode)"
        Start-Sleep -Seconds 5
    }

    if (Test-CidInstalled) {
        Write-Log "FAILURE: $appName still appears installed. See $installerLog" "ERROR"
        exit 1
    } else {
        Write-Log "SUCCESS: $appName uninstalled."
    }

    Write-Log "===== Finished ====="
}
catch {
    Write-Log "UNHANDLED ERROR: $($_.Exception.Message)" "ERROR"
    Write-Log $_.ScriptStackTrace "ERROR"
    exit 1
}
finally {
    if (Test-Path $installerPath) {
        Remove-Item $installerPath -Force
        Write-Output "Cleaned up installer from $downloadDir (logs kept in $logDir)"
    }
    try { Stop-Transcript | Out-Null } catch {}
}
