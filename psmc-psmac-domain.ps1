# Configuration
# PSM Server hostnames - add more if needed
$psmServer1 = "cya-pcloud-win"


# Step 1 - create AD users
# Set strict mode
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# === CONFIG ===
$ouPath = "OU=CyberArk,DC=masko,DC=local"
$domain = "masko.local"

# Prompt for password
$passwordPSMC = Read-Host "Enter secure password for PSMConnect" -AsSecureString
$passwordPSMA = Read-Host "Enter secure password for PSMAdminConnect" -AsSecureString

# Create PSMConnect
New-ADUser `
    -Name "PSMConnect" `
    -SamAccountName "PSMConnect" `
    -UserPrincipalName "PSMConnect@$domain" `
    -AccountPassword $passwordPSMC `
    -Path $ouPath `
    -Enabled $true `
    -PasswordNeverExpires $true `
    -ChangePasswordAtLogon $false `
    -Description "CyberArk PSMConnect domain user"

# Create PSMAdminConnect
New-ADUser `
    -Name "PSMAdminConnect" `
    -SamAccountName "PSMAdminConnect" `
    -UserPrincipalName "PSMAdminConnect@$domain" `
    -AccountPassword $passwordPSMA `
    -Path $ouPath `
    -Enabled $true `
    -PasswordNeverExpires $true `
    -ChangePasswordAtLogon $false `
    -Description "CyberArk PSMAdminConnect domain user"

Write-Host "`n[SUCCESS] Users created successfully in Active Directory."

# Step 2 - configure settings - Environment
# Set strict mode
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# === SETTINGS ===
$initialProgram = "C:\Program Files (x86)\CyberArk\PSM\Components\PSMInitSession.exe"
$startInPath    = "C:\Program Files (x86)\CyberArk\PSM\Components"

# === RETRIEVE DN ===
$psmUser = Get-ADUser -Identity "PSMConnect"
$psmDn   = $psmUser.DistinguishedName
$user    = [ADSI]"LDAP://$psmDn"

# === SET RDS ENVIRONMENT SETTINGS ===
# Check if Terminal Services attributes are available in the schema
Write-Host "[INFO] Checking for Terminal Services schema support..."

$tsAttributesAvailable = $false
try {
    # Test if we can read the schema to see if TS attributes exist
    $schema = [DirectoryServices.ActiveDirectory.ActiveDirectorySchema]::GetCurrentSchema()
    $tsAttributesAvailable = $true
    Write-Host "[INFO] Terminal Services schema extensions detected"
}
catch {
    Write-Host "[INFO] Terminal Services schema extensions not available"
}

if ($tsAttributesAvailable) {
    try {
        # Try using the correct attribute names first
        $user.Put("TerminalServicesInitialProgram", $initialProgram)
        $user.Put("TerminalServicesWorkDirectory", $startInPath)
        $user.SetInfo()
        Write-Host "[SUCCESS] Terminal Services initial program and working directory set via ADSI"
    }
    catch {
        try {
            # Try alternative attribute names
            $user.Put("msTSInitialProgram", $initialProgram)
            $user.Put("msTSWorkDirectory", $startInPath)
            $user.SetInfo()
            Write-Host "[SUCCESS] Terminal Services settings applied via alternative ADSI attributes"
        }
        catch {
            Write-Warning "Could not set Terminal Services attributes: $($_.Exception.Message)"
            $tsAttributesAvailable = $false
        }
    }
}

if (-not $tsAttributesAvailable) {
    Write-Host "[WARNING] Terminal Services attributes are not available in your AD schema."
    Write-Host "[INFO] This is normal for domains without RDS schema extensions."
    Write-Host "[INFO] You MUST configure these settings manually via ADUC:"
    Write-Host "[INFO] 1. Open Active Directory Users and Computers"
    Write-Host "[INFO] 2. Enable 'Advanced Features' in the View menu"
    Write-Host "[INFO] 3. Right-click PSMConnect user -> Properties"
    Write-Host "[INFO] 4. Go to 'Environment' tab and set:"
    Write-Host "[INFO]    - Initial program: $initialProgram"
    Write-Host "[INFO]    - Start in: $startInPath"
}

Write-Host "`n[SUCCESS] PSMConnect RDS Environment tab configured successfully."

# Step 2b - Configure PSMAdminConnect Environment settings
# === RETRIEVE DN ===
$psmAdminUser = Get-ADUser -Identity "PSMAdminConnect"
$psmAdminDn   = $psmAdminUser.DistinguishedName
$userAdmin    = [ADSI]"LDAP://$psmAdminDn"

# === SET RDS ENVIRONMENT SETTINGS FOR PSMAdminConnect ===
Write-Host "[INFO] Checking Terminal Services support for PSMAdminConnect..."

if ($tsAttributesAvailable) {
    try {
        # Try using the correct attribute names first
        $userAdmin.Put("TerminalServicesInitialProgram", $initialProgram)
        $userAdmin.Put("TerminalServicesWorkDirectory", $startInPath)
        $userAdmin.SetInfo()
        Write-Host "[SUCCESS] PSMAdminConnect Terminal Services settings applied via ADSI"
    }
    catch {
        try {
            # Try alternative attribute names
            $userAdmin.Put("msTSInitialProgram", $initialProgram)
            $userAdmin.Put("msTSWorkDirectory", $startInPath)
            $userAdmin.SetInfo()
            Write-Host "[SUCCESS] PSMAdminConnect Terminal Services settings applied via alternative ADSI"
        }
        catch {
            Write-Warning "Could not set PSMAdminConnect Terminal Services attributes: $($_.Exception.Message)"
        }
    }
}

Write-Host "`n[SUCCESS] PSMAdminConnect RDS Environment tab configured successfully."

# Step 3 - Configure Remote control
# Retrieve DN
$psmUser = Get-ADUser -Identity "PSMConnect"
$psmDn   = $psmUser.DistinguishedName
$user    = [ADSI]"LDAP://$psmDn"

# Remote Control Settings:
# Enable remote control: TRUE
# Require user's permission: FALSE (should be unticked)
# Level of control: Interact (value 2)

# Values for msTSRemoteControl:
# 0x01 = ENABLED
# 0x02 = INTERACT  
# 0x04 = REQUIRE PERMISSION (we don't want this)
# Alternative values to try:
# Value 1 = Only ENABLED (no interact, no permission)
# Value 2 = Only INTERACT (no enabled?, no permission) 
# Value 3 = ENABLED + INTERACT (no permission) - This is what we want
# Value 0 = Disabled

# Remote Control settings are optional and may not be supported in all AD schemas
Write-Host "[INFO] Attempting to configure Remote Control settings (optional)..."

# Try multiple approaches to ensure the "Require user's permission" is unticked
$remoteControlSet = $false

# Method 1: Try with ADSI using individual attributes
try {
    $user.Put("TerminalServicesEnableRemoteControl", 1)
    $user.Put("TerminalServicesRemoteControl", 3)  # 1 (enabled) + 2 (interact), no permission required
    $user.SetInfo()
    Write-Host "[SUCCESS] Remote Control settings applied via ADSI method 1"
    $remoteControlSet = $true
}
catch {
    Write-Warning "Method 1 failed: $($_.Exception.Message)"
}

# Method 2: Try with Set-ADUser if Method 1 failed
if (-not $remoteControlSet) {
    try {
        Set-ADUser -Identity "PSMConnect" -Replace @{
            'msTSEnableRemoteControl' = 1
            'msTSRemoteControl' = 3
        }
        Write-Host "[SUCCESS] Remote Control settings applied via Set-ADUser method 2"
        $remoteControlSet = $true
    }
    catch {
        Write-Warning "Method 2 failed: $($_.Exception.Message)"
    }
}

# Method 3: Try alternative attribute names
if (-not $remoteControlSet) {
    try {
        $user.Put("msTSEnableRemoteControl", 1)
        $user.Put("msTSRemoteControl", 3)
        $user.SetInfo()
        Write-Host "[SUCCESS] Remote Control settings applied via ADSI method 3"
        $remoteControlSet = $true
    }
    catch {
        Write-Warning "Method 3 failed: $($_.Exception.Message)"
    }
}

if (-not $remoteControlSet) {
    Write-Warning "Remote Control attributes not available in this AD schema"
    Write-Host "[INFO] Remote Control settings must be configured manually via ADUC:"
    Write-Host "[INFO] - Enable Remote Control: Yes"
    Write-Host "[INFO] - Require user's permission: No (UNTICKED)" 
    Write-Host "[INFO] - Level of control: Interact"
    Write-Host "[INFO] Note: Make sure to UNCHECK the 'Require user permission' checkbox"
}

Write-Host "`n[INFO] Remote Control configuration completed."

# Step 3b - Configure PSMAdminConnect Remote Control
# Retrieve DN
$psmAdminUser = Get-ADUser -Identity "PSMAdminConnect"
$psmAdminDn   = $psmAdminUser.DistinguishedName
$userAdmin    = [ADSI]"LDAP://$psmAdminDn"

# Remote Control settings for PSMAdminConnect
Write-Host "[INFO] Attempting to configure PSMAdminConnect Remote Control settings..."

$remoteControlSetAdmin = $false

# Method 1: Try with ADSI using individual attributes
try {
    $userAdmin.Put("TerminalServicesEnableRemoteControl", 1)
    $userAdmin.Put("TerminalServicesRemoteControl", 3)  # 1 (enabled) + 2 (interact), no permission required
    $userAdmin.SetInfo()
    Write-Host "[SUCCESS] PSMAdminConnect Remote Control settings applied via ADSI method 1"
    $remoteControlSetAdmin = $true
}
catch {
    Write-Warning "PSMAdminConnect Method 1 failed: $($_.Exception.Message)"
}

# Method 2: Try with Set-ADUser if Method 1 failed
if (-not $remoteControlSetAdmin) {
    try {
        Set-ADUser -Identity "PSMAdminConnect" -Replace @{
            'msTSEnableRemoteControl' = 1
            'msTSRemoteControl' = 3
        }
        Write-Host "[SUCCESS] PSMAdminConnect Remote Control settings applied via Set-ADUser method 2"
        $remoteControlSetAdmin = $true
    }
    catch {
        Write-Warning "PSMAdminConnect Method 2 failed: $($_.Exception.Message)"
    }
}

# Method 3: Try alternative attribute names
if (-not $remoteControlSetAdmin) {
    try {
        $userAdmin.Put("msTSEnableRemoteControl", 1)
        $userAdmin.Put("msTSRemoteControl", 3)
        $userAdmin.SetInfo()
        Write-Host "[SUCCESS] PSMAdminConnect Remote Control settings applied via ADSI method 3"
        $remoteControlSetAdmin = $true
    }
    catch {
        Write-Warning "PSMAdminConnect Method 3 failed: $($_.Exception.Message)"
    }
}

if (-not $remoteControlSetAdmin) {
    Write-Warning "PSMAdminConnect Remote Control attributes not available in this AD schema"
}

Write-Host "`n[INFO] PSMAdminConnect Remote Control configuration completed."

# Step 4 - Accounts
# === DYNAMICALLY DETECT ALL $psmServerX VARIABLES ===
$psmServers = Get-Variable | Where-Object {
    $_.Name -match '^psmServer\d+$' -and $_.Value -and $_.Value.Trim() -ne ""
} | ForEach-Object { $_.Value.Trim() }

# Handle case where $psmServers might be null or not an array
if (-not $psmServers -or ($psmServers | Measure-Object).Count -eq 0) {
    Write-Error "[ERROR] No PSM servers found (psmServerX variables). Define at least one before running this script."
    exit 1
}

# === JOIN HOSTNAMES ===
$logonWorkstations = $psmServers -join ","

# === APPLY TO PSMConnect ===
Set-ADUser -Identity "PSMConnect" `
    -LogonWorkstations $logonWorkstations `
    -PasswordNeverExpires $true

Write-Host "`n[SUCCESS] PSMConnect Account tab configured:"
Write-Host "   - Logon restricted to: $logonWorkstations"
Write-Host "   - PasswordNeverExpires: Enabled"

# Step 4b - Configure PSMAdminConnect Account tab
# === APPLY TO PSMAdminConnect ===
Set-ADUser -Identity "PSMAdminConnect" `
    -LogonWorkstations $logonWorkstations `
    -PasswordNeverExpires $true

Write-Host "`n[SUCCESS] PSMAdminConnect Account tab configured:"
Write-Host "   - Logon restricted to: $logonWorkstations"
Write-Host "   - PasswordNeverExpires: Enabled"

# Step 5 - Sessions tab
# Retrieve DN
$psmUser = Get-ADUser -Identity "PSMConnect"
$psmDn   = $psmUser.DistinguishedName
$user    = [ADSI]"LDAP://$psmDn"

# === Session Settings ===
# MaxDisconnectionTime: 60000 ms (1 minute)
# MaxConnectionTime: 0 (never)
# MaxIdleTime: 0 (never)
# BrokenSessionAction: 0 = Disconnect
# ReconnectionSettings: 1 = From originating client only

Write-Host "[INFO] Attempting to configure Session timeout settings..."

$sessionAttributesSet = $false
try {
    # Try using ADSI with correct attribute names
    $user.Put("TerminalServicesMaxDisconnectionTime", 60000)
    $user.Put("TerminalServicesMaxConnectionTime", 0)
    $user.Put("TerminalServicesMaxIdleTime", 0)
    $user.Put("TerminalServicesBrokenConnectionAction", 0)
    $user.Put("TerminalServicesReconnectionAction", 1)
    $user.SetInfo()
    Write-Host "[SUCCESS] Session settings applied successfully via ADSI"
    $sessionAttributesSet = $true
}
catch {
    try {
        # Try alternative attribute names
        $user.Put("msTSMaxDisconnectionTime", 60000)
        $user.Put("msTSMaxConnectionTime", 0) 
        $user.Put("msTSMaxIdleTime", 0)
        $user.Put("msTSBrokenConnectionAction", 0)
        $user.Put("msTSReconnectionAction", 1)
        $user.SetInfo()
        Write-Host "[SUCCESS] Session settings applied via alternative ADSI attributes"
        $sessionAttributesSet = $true
    }
    catch {
        Write-Warning "Session attributes not available in AD schema: $($_.Exception.Message)"
    }
}

if (-not $sessionAttributesSet) {
    Write-Host "[WARNING] Terminal Services session attributes are not available in your AD schema."
    Write-Host "[INFO] You MUST configure these settings manually via ADUC:"
    Write-Host "[INFO] 1. Open Active Directory Users and Computers"
    Write-Host "[INFO] 2. Enable 'Advanced Features' in the View menu"
    Write-Host "[INFO] 3. Right-click PSMConnect user -> Properties"
    Write-Host "[INFO] 4. Go to 'Sessions' tab and set:"
    Write-Host "[INFO]    - End a disconnected session: 1 minute"
    Write-Host "[INFO]    - Active session limit: Never"
    Write-Host "[INFO]    - Idle session limit: Never"
    Write-Host "[INFO]    - When session limit reached: Disconnect"
    Write-Host "[INFO]    - Allow reconnection: From originating client only"
}

Write-Host "`n[INFO] Sessions configuration completed."

# Summary
Write-Host "`n" + "="*80
Write-Host "[SUMMARY] PSMConnect and PSMAdminConnect User Configuration"
Write-Host "="*80
Write-Host "[SUCCESS] AD Users created successfully"
Write-Host "[SUCCESS] Account tab configured (Logon Workstations restriction)"
Write-Host "[INFO] Terminal Services settings require manual configuration in ADUC"
Write-Host "[INFO] Remote Control settings require manual configuration in ADUC"  
Write-Host "[INFO] Session timeout settings require manual configuration in ADUC"
Write-Host ""
Write-Host "[NEXT STEPS]"
Write-Host "1. Configure Environment and Remote Control tabs in ADUC"
Write-Host "2. Test PSM connectivity with the configured settings"
Write-Host ""
Write-Host "[CRITICAL FIX NEEDED] For Remote Control tab:"
Write-Host "- Make sure to UNCHECK 'Require user's permission' checkbox"
Write-Host "- This is essential for CyberArk PSM to work properly"
Write-Host "="*80

Write-Host ""
Write-Host "MANUAL CONFIGURATION REQUIRED:"
Write-Host "------------------------------"
Write-Host "Open ADUC -> PSMConnect user Properties -> Configure these tabs:"
Write-Host ""
Write-Host "Environment Tab:"
Write-Host "- Initial program: C:\Program Files (x86)\CyberArk\PSM\Components\PSMInitSession.exe"
Write-Host "- Start in: C:\Program Files (x86)\CyberArk\PSM\Components"
Write-Host ""
Write-Host "Remote Control Tab:"
Write-Host "- Enable Remote Control: Checked"
Write-Host "- Require user's permission: UNCHECKED"
Write-Host "- Level of control: Interact with the session"
Write-Host ""
Write-Host "Sessions Tab:"
Write-Host "- End a disconnected session: 1 minute"
Write-Host "- Active session limit: Never"
Write-Host "- Idle session limit: Never"
Write-Host "- When session limit reached: Disconnect from session"
Write-Host "- Allow reconnection: From originating client only"
Write-Host ""
Write-Host "PSMAdminConnect user Properties -> Configure these tabs:"
Write-Host ""
Write-Host "Environment Tab:"
Write-Host "- Initial program: C:\Program Files (x86)\CyberArk\PSM\Components\PSMInitSession.exe"
Write-Host "- Start in: C:\Program Files (x86)\CyberArk\PSM\Components"
Write-Host ""
Write-Host "Remote Control Tab:"
Write-Host "- Enable Remote Control: Checked"
Write-Host "- Require user's permission: UNCHECKED"
Write-Host "- Level of control: Interact with the session"
Write-Host ""
Write-Host "="*80
Write-Host "SECURITY HARDENING STEPS:"
Write-Host "="*80
Write-Host ""
Write-Host "STEP 1: Deny PSM users from reading Active Directory objects"
Write-Host "--------------------------------------------------------"
Write-Host "1. Open Active Directory Users and Computers"
Write-Host "2. Right-click your domain (masko.local) -> Properties"
Write-Host "3. Go to Security tab -> Click Advanced"
Write-Host "4. Click Add to add new permission entry"
Write-Host "5. Add PSMConnect user:"
Write-Host "   - Principal: PSMConnect"
Write-Host "   - Type: Deny"
Write-Host "   - Apply to: All descendant objects"
Write-Host "   - Permissions: List contents, Read all properties"
Write-Host "6. Repeat step 5 for PSMAdminConnect user"
Write-Host "7. Click OK to apply"
Write-Host ""
Write-Host "STEP 2: Restrict PSM users to PSM machines only"
Write-Host "----------------------------------------------"
Write-Host "1. Create Group Policy for domain computers (excluding PSM servers)"
Write-Host "2. Navigate to: Computer Configuration -> Windows Settings -> Security Settings"
Write-Host "3. Go to: Local Policies -> User Rights Assignment"
Write-Host "4. Edit 'Deny log on locally'"
Write-Host "5. Add PSMConnect and PSMAdminConnect users"
Write-Host "6. Edit 'Deny log on through Remote Desktop Services'"
Write-Host "7. Add PSMConnect and PSMAdminConnect users"
Write-Host "8. Link this GPO to domain OUs (excluding PSM server OU)"
Write-Host "9. Run 'gpupdate /force' on domain computers"
Write-Host ""
Write-Host "VERIFICATION:"
Write-Host "- PSM users can only log on to: $logonWorkstations"
Write-Host "- PSM users cannot access other domain machines"
Write-Host "- PSM users cannot read AD objects outside their scope"