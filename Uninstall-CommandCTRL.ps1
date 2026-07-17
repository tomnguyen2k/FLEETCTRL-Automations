# -------------------------------------------------------
# Liquidware CommandCTRL Agent — Uninstall
# -------------------------------------------------------
#Name: CommandCTRL Agent (Uninstall)
#description: Uninstalls the Liquidware CommandCTRL agent (ccagent)
#tags: liquidware, commandctrl, ccagent, uninstall, cleanup
#Type: utility
#Category: Monitoring & Diagnostics
#Version: 26.6.24.2144
#DetectionRule: file:C:\Program Files\Liquidware\CommandCtrl\ccagent.exe

# The CommandCTRL Agent is a standard MSI, so removal is done with
# msiexec /x on the same package. This script downloads the MSI from Azure Blob
# storage to C:\temp, runs the silent uninstall, then deletes the MSI.
# A full debug transcript is kept in C:\temp\CommandCTRL-Logs\ (survives cleanup).

$appName       = "CommandCTRL Agent (Uninstall)"
$installerName = "CommandCTRL.Agent.amd64-26.6.24.2144.msi"

# ---- Installer hosted in Azure Blob storage (must match install script) ----
$blobBaseUrl   = "https://tomnstorage1.blob.core.windows.net/installers"
$sasToken      = "?sp=r&st=2026-07-17T18:24:12Z&se=2035-07-18T02:39:12Z&spr=https&sv=2026-02-06&sr=b&sig=oIzFLxQ1BSAYG%2FvTlHCWsXQkvkEldoZMHoyF3YgYFaw%3D"
$url           = "$blobBaseUrl/$installerName$sasToken"

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName
$detectPath    = "C:\Program Files\Liquidware\CommandCtrl\ccagent.exe"

# ---- Persistent log location (survives installer cleanup) ----
$logDir        = "C:\temp\CommandCTRL-Logs"
if (-not (Test-Path -PathType Container $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$stamp         = Get-Date -Format "yyyyMMdd-HHmmss"
$transcriptLog = Join-Path $logDir "uninstall-transcript-$stamp.log"
$eventLog      = Join-Path $logDir "uninstall-events-$stamp.log"
$msiLog        = Join-Path $logDir "uninstall-msi-$stamp.log"

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Output $line
    Add-Content -Path $eventLog -Value $line
}

function Get-Installer {
    param([string]$Source, [string]$Dest)
    try {
        Import-Module BitsTransfer -ErrorAction Stop
        Write-Log "Downloading via BITS: $installerName"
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

    if (-not (Test-Path $detectPath)) {
        Write-Log "$appName is not installed — nothing to uninstall."
        Write-Log "===== Finished (no-op) ====="
        exit 0
    }

    Write-Log "Existing CommandCTRL services before removal:"
    Get-Service | Where-Object { $_.DisplayName -match "CommandCtrl|ccagent|Liquidware" } |
        ForEach-Object { Write-Log ("Service: {0} = {1}" -f $_.Name, $_.Status) }

    if (-not (Test-Path -PathType Container $downloadDir)) {
        New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
    }

    Write-Log "Downloading MSI from blob..."
    Get-Installer -Source $url -Dest $installerPath
    Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"

    Write-Log "Uninstalling (msiexec /x, silent)..."
    $p = Start-Process msiexec.exe -ArgumentList "/x `"$installerPath`" /qn /norestart /l*v `"$msiLog`"" -Wait -PassThru
    Write-Log "msiexec uninstall exit code: $($p.ExitCode)"
    if ($p.ExitCode -eq 3010) { Write-Log "Exit 3010: uninstall succeeded, reboot required." "WARN" }

    Start-Sleep -Seconds 5
    if (Test-Path $detectPath) {
        Write-Log "FAILURE: $appName still appears installed. See $msiLog" "ERROR"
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
        Write-Output "Cleaned up MSI from $downloadDir (logs kept in $logDir)"
    }
    try { Stop-Transcript | Out-Null } catch {}
}
