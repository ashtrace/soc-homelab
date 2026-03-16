$ErrorActionPreference = "Stop"
Set-ExecutionPolicy Bypass -Scope Process -Force

############################################################
# CONFIG FILE LOCATION (shared from SOC Vagrant VM)
############################################################

$CONFIG_FILE = "C:\vagrant\elastic_config.txt"

if (!(Test-Path $CONFIG_FILE)) {
    Write-Host "[-] elastic_config.txt not found"
    exit 1
}

############################################################
# PARSE CONFIG VALUES
############################################################

$content = Get-Content $CONFIG_FILE

$ELASTIC_PASSWORD = ($content | Select-String "elastic password").ToString().Split(":")[1].Trim()
$ELASTIC_VERSION  = ($content | Select-String "Elasticsearch version").ToString().Split(":")[1].Trim()
$ENROLL_TOKEN     = ($content | Select-String "Enrollment token for windows").ToString().Split(":")[1].Trim()

$SIEM_IP = "192.168.56.20"

Write-Host "[+] Detected Elastic version: $ELASTIC_VERSION"

############################################################
# WAIT FOR FLEET SERVER
############################################################

Write-Host "[*] Waiting for Fleet Server..."

while (!(Test-NetConnection -ComputerName $SIEM_IP -Port 8220 -InformationLevel Quiet)) {

    Write-Host "    Fleet not ready yet..."
    Start-Sleep 5

}

Write-Host "[+] Fleet reachable"

############################################################
# ENABLE WINDOWS AUDITING
############################################################

Write-Host "[*] Enabling Windows audit logging..."

auditpol /set /category:* /success:enable /failure:enable

reg add HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\System\Audit `
 /v ProcessCreationIncludeCmdLine_Enabled `
 /t REG_DWORD /d 1 /f

############################################################
# ENABLE POWERSHELL LOGGING
############################################################

Write-Host "[*] Enabling PowerShell logging..."

reg add HKLM\Software\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging `
 /v EnableScriptBlockLogging /t REG_DWORD /d 1 /f

reg add HKLM\Software\Policies\Microsoft\Windows\PowerShell\ModuleLogging `
 /v EnableModuleLogging /t REG_DWORD /d 1 /f

reg add HKLM\Software\Policies\Microsoft\Windows\PowerShell\ModuleLogging\ModuleNames `
 /v "*" /t REG_SZ /d "*" /f

############################################################
# INSTALL SYSMON
############################################################

Write-Host "[*] Installing Sysmon..."

Set-Location C:\Windows\Temp

Invoke-WebRequest `
 https://download.sysinternals.com/files/Sysmon.zip `
 -OutFile Sysmon.zip

Expand-Archive Sysmon.zip -Force

Set-Location C:\Windows\Temp\Sysmon\

Invoke-WebRequest `
 https://raw.githubusercontent.com/olafhartong/sysmon-modular/refs/heads/master/sysmonconfig.xml `
 -OutFile sysmonconfig.xml

.\Sysmon64.exe -accepteula -i sysmonconfig.xml

if (!(Get-Service Sysmon64 -ErrorAction SilentlyContinue)) {

    Write-Host "[-] Sysmon install failed"
    exit 1

}

Write-Host "[+] Sysmon installed"

############################################################
# DOWNLOAD ELASTIC AGENT MATCHING SIEM VERSION
############################################################

Write-Host "[*] Downloading Elastic Agent $ELASTIC_VERSION..."

Set-Location C:\Windows\Temp

$agentZip = "elastic-agent-$ELASTIC_VERSION-windows-x86_64.zip"

Invoke-WebRequest `
 https://artifacts.elastic.co/downloads/beats/elastic-agent/$agentZip `
 -OutFile $agentZip

Expand-Archive $agentZip -Force

Set-Location "elastic-agent-$ELASTIC_VERSION-windows-x86_64\elastic-agent-$ELASTIC_VERSION-windows-x86_64"

############################################################
# INSTALL AND ENROLL AGENT
############################################################

Write-Host "[*] Installing Elastic Agent..."

.\elastic-agent.exe install  --url=https://${SIEM_IP}:8220 --enrollment-token=$ENROLL_TOKEN --insecure --force

############################################################

Write-Host "[+] Endpoint successfully enrolled into SOC"

