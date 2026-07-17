# -------------------------------------------------------
# Liquidware CommandCTRL Agent — Install
# -------------------------------------------------------
#Name: CommandCTRL Agent (Install)
#description: Installs and registers the Liquidware CommandCTRL agent (ccagent) to your tenant
#tags: liquidware, commandctrl, ccagent, monitoring, agent
#Type: app
#Category: Monitoring & Diagnostics
#Version: 26.6.24.2144
#Uninstall: Re-run with --uninstall (runs msiexec /x on the MSI)
#DetectionRule: file:C:\Program Files\Liquidware\CommandCtrl\ccagent.exe

# Downloads the CommandCTRL Agent MSI from Azure Blob storage to C:\temp,
# installs it silently against your tenant, then removes the MSI from C:\temp.
# A full debug transcript is kept in C:\temp\CommandCTRL-Logs\ (survives cleanup).
#
# SECURITY NOTE: TENANTID and APIKEY below are tenant credentials. This repo is
# public, so anyone who can read it can see them. Move to a private repo /
# secret store if that is a concern.

$appName       = "CommandCTRL Agent (Install)"
$installerName = "CommandCTRL.Agent.amd64-26.6.24.2144.msi"

# ---- Installer hosted in Azure Blob storage ----
$blobBaseUrl   = "https://tomnstorage1.blob.core.windows.net/installers"
$sasToken      = "?sp=r&st=2026-07-17T18:24:12Z&se=2035-07-18T02:39:12Z&spr=https&sv=2026-02-06&sr=b&sig=oIzFLxQ1BSAYG%2FvTlHCWsXQkvkEldoZMHoyF3YgYFaw%3D"
$url           = "$blobBaseUrl/$installerName$sasToken"

# ---- Tenant registration ----
$tenantId      = "5674056481"
$apiKey        = "AWBCT2CUSR79A87N8L9J"

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName
$detectPath    = "C:\Program Files\Liquidware\CommandCtrl\ccagent.exe"

# ---- Persistent log location (survives installer cleanup) ----
$logDir        = "C:\temp\CommandCTRL-Logs"
if (-not (Test-Path -PathType Container $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$stamp         = Get-Date -Format "yyyyMMdd-HHmmss"
$transcriptLog = Join-Path $logDir "install-transcript-$stamp.log"
$eventLog      = Join-Path $logDir "install-events-$stamp.log"
$msiLog        = Join-Path $logDir "install-msi-$stamp.log"

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Output $line
    Add-Content -Path $eventLog -Value $line
}

function Get-Installer {
    # Downloads a (potentially large) file. Prefers BITS, falls back to Invoke-WebRequest.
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

# Ensure C:\temp exists
if (-not (Test-Path -PathType Container $downloadDir)) {
    New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
}

Start-Transcript -Path $transcriptLog -Force | Out-Null
try {
    Write-Log "===== $appName deployment started ====="
    Write-Log "Computer      : $env:COMPUTERNAME"
    Write-Log "User context  : $(whoami)"
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Log "Elevated admin: $isAdmin"
    Write-Log "OS            : $((Get-CimInstance Win32_OperatingSystem).Caption)"
    Write-Log "Tenant ID     : $tenantId"
    Write-Log "Pre-existing install: $(if (Test-Path $detectPath) { 'yes' } else { 'none detected' })"

    # ---- Uninstall mode: FleetCTRL re-runs this script with --uninstall for Remove ----
    if ($args -contains '--uninstall') {
        Write-Log "Uninstall mode requested."
        try {
            Write-Log "Downloading MSI from blob for uninstall..."
            Get-Installer -Source $url -Dest $installerPath
            Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"
            $p = Start-Process msiexec.exe -ArgumentList "/x `"$installerPath`" /qn /norestart /l*v `"$msiLog`"" -Wait -PassThru
            Write-Log "msiexec uninstall exit code: $($p.ExitCode)"
        }
        finally {
            if (Test-Path $installerPath) { Remove-Item $installerPath -Force; Write-Log "Removed MSI from $downloadDir" }
        }
        Write-Log "===== Uninstall finished ====="
        exit 0
    }

    # ---- Install ----
    Write-Log "Downloading $appName MSI..."
    try {
        Get-Installer -Source $url -Dest $installerPath
        Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"
    } catch {
        Write-Log "DOWNLOAD FAILED: $($_.Exception.Message)" "ERROR"
        throw
    }

    $msiArgs = "/i `"$installerPath`" /qn /norestart TENANTID=`"$tenantId`" APIKEY=`"$apiKey`" /l*v `"$msiLog`""
    Write-Log "Running msiexec /i (silent) with TENANTID/APIKEY..."
    $proc = Start-Process msiexec.exe -ArgumentList $msiArgs -Wait -PassThru
    Write-Log "msiexec exit code: $($proc.ExitCode)"
    # 0 = success, 3010 = success but reboot required
    if ($proc.ExitCode -eq 3010) { Write-Log "Exit 3010: install succeeded, reboot required." "WARN" }

    Start-Sleep -Seconds 5
    if (Test-Path $detectPath) {
        Write-Log "SUCCESS: agent detected at $detectPath"
        Get-Service | Where-Object { $_.DisplayName -match "CommandCtrl|ccagent|Liquidware" } |
            ForEach-Object { Write-Log ("Service: {0} = {1}" -f $_.Name, $_.Status) }
    } else {
        Write-Log "FAILURE: ccagent.exe not found after install. See MSI log $msiLog" "ERROR"
        exit 1
    }

    Write-Log "===== Deployment finished successfully ====="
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
