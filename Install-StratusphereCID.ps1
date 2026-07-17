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
# DEBUG LOGGING (added for troubleshooting a failed deploy):
#   * A full PowerShell transcript of every step, exit codes, and environment
#     detail is written to  C:\temp\StratusphereCID-Logs\  and is NOT deleted
#     on cleanup, so it survives the run for you to inspect / send to Liquidware.
#   * Set $EnableAgentDebug = $true to also switch the CID agent itself to
#     LOGLEVEL 7 (per Liquidware KB 210640483) so the agent's own callback logs
#     are captured. Remember to set it back afterward (run with -disableagentdebug,
#     or re-deploy with $EnableAgentDebug = $false) — LOGLEVEL 7 grows fast.

$appName       = "Stratusphere CID Key (Install)"
$installerName = "install-connectorID-Key-6_7_1-2-winTrimmed.exe"

# ---- Installer hosted in external blob storage (larger than GitHub's limits) ----
# Azure Blob:  https://<account>.blob.core.windows.net/<container>
#   - Public container: use the base URL as-is.
#   - Private container: append a SAS token to $sasToken (starts with "?sv=...").
# Amazon S3:   https://<bucket>.s3.<region>.amazonaws.com   (public object or presigned URL)
$blobBaseUrl   = "https://tomnstorage1.blob.core.windows.net/installers"
$sasToken      = "?sp=r&st=2026-07-17T16:26:38Z&se=2035-07-18T00:41:38Z&spr=https&sv=2026-02-06&sr=b&sig=8nXbJbZ8tV0U6ulK6onN8ov%2Bs2810LLdbDT0u2NpRJc%3D"
$url           = "$blobBaseUrl/$installerName$sasToken"

$hubAddress    = ""   # optional: e.g. "hub.yourdomain.com" (skip if already baked into the installer)
$machineGroup  = ""   # optional: MACHINEGROUP value to assign
$userGroup     = ""   # optional: USERGROUP value to assign

$EnableAgentDebug = $true   # set the CID agent to LOGLEVEL 7 after install (troubleshooting)

$downloadDir   = "C:\temp"
$installerPath = Join-Path $downloadDir $installerName

# ---- Persistent log location (survives installer cleanup) ----
$logDir        = "C:\temp\StratusphereCID-Logs"
if (-not (Test-Path -PathType Container $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$stamp         = Get-Date -Format "yyyyMMdd-HHmmss"
$transcriptLog = Join-Path $logDir "install-transcript-$stamp.log"
$eventLog      = Join-Path $logDir "install-events-$stamp.log"
$installerLog  = Join-Path $logDir "installer-msi-$stamp.log"

# Candidate install paths (Liquidware has used both "Liquidware" and "Liquidware Labs")
$idcontrolPaths = @(
    "C:\Program Files\Liquidware Labs\Connector ID\idcontrol.exe",
    "C:\Program Files\Liquidware\Connector ID\idcontrol.exe",
    "C:\Program Files (x86)\Liquidware Labs\Connector ID\idcontrol.exe"
)
$logconfigPaths = @(
    "C:\Program Files\Liquidware\Connector ID\logconfig",
    "C:\Program Files\Liquidware Labs\Connector ID\logconfig",
    "C:\Program Files (x86)\Liquidware Labs\Connector ID\logconfig"
)

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Output $line              # goes to FleetCTRL run output
    Add-Content -Path $eventLog -Value $line
}

function Get-IdControlPath {
    foreach ($p in $idcontrolPaths) { if (Test-Path $p) { return $p } }
    return $null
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

function Get-LogConfigPath {
    foreach ($p in $logconfigPaths) { if (Test-Path $p) { return $p } }
    return $null
}

function Enable-AgentDebug {
    # Sets LOGLEVEL: 7 in the agent's logconfig and restarts services (KB 210640483)
    $cfg = Get-LogConfigPath
    $idc = Get-IdControlPath
    if (-not $cfg) { Write-Log "logconfig not found — cannot enable agent debug." "WARN"; return }
    if (-not $idc) { Write-Log "idcontrol not found — cannot restart services for agent debug." "WARN"; return }
    try {
        Write-Log "Enabling CID agent debug: setting LOGLEVEL 7 in $cfg"
        Start-Process -FilePath $idc -ArgumentList "stop" -Wait -NoNewWindow
        $content = Get-Content $cfg
        if ($content -match '^\s*LOGLEVEL\s*:') {
            $content = $content -replace '^\s*LOGLEVEL\s*:.*', 'LOGLEVEL: 7'
        } else {
            $content += 'LOGLEVEL: 7'
        }
        Set-Content -Path $cfg -Value $content
        Start-Process -FilePath $idc -ArgumentList "start" -Wait -NoNewWindow
        Start-Process -FilePath $idc -ArgumentList "debug on" -Wait -NoNewWindow
        Write-Log "CID agent debug enabled (LOGLEVEL 7). Agent .txt logs live next to logconfig."
    } catch {
        Write-Log "Failed to enable agent debug: $($_.Exception.Message)" "ERROR"
    }
}

Start-Transcript -Path $transcriptLog -Force | Out-Null
try {
    # ---- Environment diagnostics ----
    Write-Log "===== $appName deployment started ====="
    Write-Log "Computer      : $env:COMPUTERNAME"
    Write-Log "User context  : $(whoami)"
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Log "Elevated admin: $isAdmin"
    Write-Log "OS            : $((Get-CimInstance Win32_OperatingSystem).Caption) ($([Environment]::OSVersion.Version))"
    Write-Log "PowerShell    : $($PSVersionTable.PSVersion)"
    Write-Log "Source URL    : $url"
    $existing = Get-IdControlPath
    Write-Log "Pre-existing install: $(if ($existing) { $existing } else { 'none detected' })"

    # Ensure C:\temp exists
    if (-not (Test-Path -PathType Container $downloadDir)) {
        New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
        Write-Log "Created download dir $downloadDir"
    }

    # ---- Uninstall mode: FleetCTRL re-runs this script with --uninstall for Remove ----
    if ($args -contains '--uninstall') {
        Write-Log "Uninstall mode requested."
        try {
            Write-Log "Downloading installer from $url"
            Get-Installer -Source $url -Dest $installerPath
            Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"
            $p = Start-Process -FilePath $installerPath `
                -ArgumentList "/s REMOVE=TRUE /l=`"$installerLog`"" `
                -Wait -NoNewWindow -PassThru
            Write-Log "Uninstaller exit code: $($p.ExitCode)"
        }
        finally {
            if (Test-Path $installerPath) { Remove-Item $installerPath -Force; Write-Log "Removed installer from $downloadDir" }
        }
        Write-Log "===== Uninstall finished ====="
        exit 0
    }

    # ---- Install ----
    Write-Log "Downloading $appName installer..."
    try {
        Get-Installer -Source $url -Dest $installerPath
        Write-Log "Downloaded $((Get-Item $installerPath).Length) bytes to $installerPath"
    } catch {
        Write-Log "DOWNLOAD FAILED: $($_.Exception.Message)" "ERROR"
        throw
    }

    $installArgs = "/s"
    if ($hubAddress)   { $installArgs += " HUBADDRESS=$hubAddress" }
    if ($machineGroup) { $installArgs += " MACHINEGROUP=$machineGroup" }
    if ($userGroup)    { $installArgs += " USERGROUP=$userGroup" }
    $installArgs += " /l=`"$installerLog`""

    Write-Log "Running installer with args: $installArgs"
    $proc = Start-Process -FilePath $installerPath -ArgumentList $installArgs -Wait -NoNewWindow -PassThru
    Write-Log "Installer exit code: $($proc.ExitCode)"

    Start-Sleep -Seconds 5
    $idcontrol = Get-IdControlPath
    if ($idcontrol) {
        Write-Log "SUCCESS: install detected at $idcontrol"
        try {
            $ver = & $idcontrol version 2>&1
            Write-Log "Agent version: $ver"
            $status = & $idcontrol status 2>&1
            Write-Log "Agent status: $status"
        } catch { Write-Log "idcontrol query failed: $($_.Exception.Message)" "WARN" }

        Write-Log "Logging CID service states..."
        Get-Service | Where-Object { $_.DisplayName -match "Connector ID|Liquidware" } |
            ForEach-Object { Write-Log ("Service: {0} = {1}" -f $_.Name, $_.Status) }

        if ($EnableAgentDebug) { Enable-AgentDebug }

        Write-Log "Forcing initial callback to Hub..."
        $cb = & $idcontrol callback 2>&1
        Write-Log "Callback result: $cb"
    } else {
        Write-Log "FAILURE: idcontrol.exe not found after install. See installer log $installerLog" "ERROR"
        Write-Log "===== Deployment finished with errors ====="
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
    # ---- Remove only the installer; KEEP the logs in $logDir ----
    if (Test-Path $installerPath) {
        Remove-Item $installerPath -Force
        Write-Output "Cleaned up installer from $downloadDir (logs kept in $logDir)"
    }
    try { Stop-Transcript | Out-Null } catch {}
}
