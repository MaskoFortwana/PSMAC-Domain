# CyberArk PSM Domain Account Configuration Scripts

This package contains three PowerShell scripts to configure CyberArk PSM with domain accounts instead of local accounts.

## Prerequisites

- **Active Directory**: Domain environment with appropriate permissions
- **CyberArk PAS**: Authenticated psPAS PowerShell module session
- **PSM Server**: Access with administrative privileges
- **PowerShell**: 5.1 or later with execution policy allowing script execution

## Script Overview

| Script | Purpose | Run Location |
|--------|---------|--------------|
| `psmc-psmac-domain.ps1` | Create AD users and configure domain settings | Domain Controller or AD management workstation |
| `psmc-psmac-domain-pspas.ps1` | Create CyberArk platform and accounts via PAS API | Machine with psPAS module and CyberArk connectivity |
| `psmc-psmac-domain-psmserver.ps1` | Configure PSM server for domain accounts | PSM Server (as Administrator) |

## Step-by-Step Implementation

### Step 1: Domain Configuration
**Location**: Domain Controller or AD management workstation  
**Script**: `psmc-psmac-domain.ps1`

```powershell
# Edit variables at top of script:
$psmServer1 = "your-psm-hostname"  # Add more $psmServer2, etc. as needed
$ouPath = "OU=CyberArk,DC=yourdomain,DC=com"
$domain = "yourdomain.com"

# Execute script
.\psmc-psmac-domain.ps1
```

**Actions performed**:
- Creates PSMConnect and PSMAdminConnect AD users
- Sets password policies and logon restrictions
- Attempts automated Terminal Services configuration
- Provides manual configuration steps for ADUC

#### Manual Steps Required After Step 1

**Active Directory Users and Computers (ADUC)**  
Configure for both PSMConnect and PSMAdminConnect users:

**Environment Tab**:
- Initial program: `C:\Program Files (x86)\CyberArk\PSM\Components\PSMInitSession.exe`
- Start in: `C:\Program Files (x86)\CyberArk\PSM\Components`

**Remote Control Tab**:
- Enable Remote Control: ✅ Checked
- Require user's permission: ❌ **UNCHECKED** (Critical)
- Level of control: Interact with the session

**Sessions Tab** (PSMConnect only):
- End a disconnected session: 1 minute
- Active session limit: Never
- Idle session limit: Never
- When session limit reached: Disconnect from session
- Allow reconnection: From originating client only

**Security Hardening**:

*AD Object Access Restriction*:
1. **Domain Properties > Security > Advanced > Add**
2. **Add deny permissions for PSMConnect and PSMAdminConnect**:
   - Type: Deny
   - Apply to: All descendant objects
   - Permissions: List contents, Read all properties

*Domain Computer Logon Restriction*:
1. **Create GPO for domain computers (exclude PSM servers)**
2. **User Rights Assignment**:
   - "Deny log on locally": Add PSMConnect, PSMAdminConnect
   - "Deny log on through Remote Desktop Services": Add PSMConnect, PSMAdminConnect
3. **Link GPO to appropriate OUs, run `gpupdate /force`**

### Step 2: CyberArk PAS Configuration
**Location**: Machine with psPAS module  
**Script**: `psmc-psmac-domain-pspas.ps1`

```powershell
# Edit variables at top of script:
$DomainNETBIOS = "YOURDOMAIN"
$CPMName = "your-cpm-name"
$TargetPlatformID = "WinDomain"  # Source platform to copy
$SafeName = "PSM"
$Address = "yourdomain.com"

# Execute script (requires active psPAS session)
.\psmc-psmac-domain-pspas.ps1
```

**Actions performed**:
- Duplicates existing platform for PSM domain accounts
- Removes connection components from new platform
- Creates PSMConnect and PSMAdminConnect accounts in CyberArk
- Assigns CPM to PSM safe
- Displays configuration values for next steps

#### Manual Steps Required After Step 2

**CyberArk Portal Configuration**:
1. **Administration > Configuration Options**
2. **Privileged Session Management > Configured PSM Servers > {Server} > Connection Details**
3. Update:
   - **Object**: `Operating System-WIN-DOM-PSMADMIN-ACCOUNT-domain.com-PSMConnect`
   - **AdminObject**: `Operating System-WIN-DOM-PSMADMIN-ACCOUNT-domain.com-PSMAdminConnect`

**Group Policy Configuration**:
1. **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > User Rights Assignment**
2. **"Allow log on through Remote Desktop Services"**: Add `DOMAIN\PSMConnect` and `DOMAIN\PSMAdminConnect`
3. **Computer Configuration > Policies > Administrative Templates > Windows Components > Remote Desktop Services > Remote Desktop Session Host > Security**
4. **"Do not allow local administrators to customize permissions"**: Set to **Not configured**

### Step 3: PSM Server Configuration
**Location**: PSM Server (as Administrator)  
**Script**: `psmc-psmac-domain-psmserver.ps1`

```powershell
# BEFORE EXECUTION: Update variables with values from Step 2:
$PSMServerAdminId = "Operating System-WIN-DOM-PSMADMIN-ACCOUNT-domain.com-PSMAdminConnect"
$DomainNETBIOS = "YOURDOMAIN"

# Execute script
.\psmc-psmac-domain-psmserver.ps1
```

**Actions performed**:
- Updates `basic_psm.ini` with domain account settings
- Restarts CyberArk PSM service
- Runs PSM hardening and AppLocker scripts
- Configures local groups and permissions
- Sets Terminal Services permissions
- Prompts for server restart

## Configuration Variables Transfer

Copy these values from **Step 2** output to **Step 3** script:

```powershell
# From psmc-psmac-domain-pspas.ps1 output:
PSMServerAdminId = "Operating System-WIN-DOM-PSMADMIN-ACCOUNT-domain.com-PSMAdminConnect"
DomainNETBIOS = "YOURDOMAIN"

# Update these in psmc-psmac-domain-psmserver.ps1:
$PSMServerAdminId = "Operating System-WIN-DOM-PSMADMIN-ACCOUNT-domain.com-PSMAdminConnect"
$DomainNETBIOS = "YOURDOMAIN"
```

## Troubleshooting

### Common Issues
- **Service restart fails**: Check `basic_psm.ini` encoding (should be ANSI/ASCII without BOM)
- **Hardening scripts fail**: Run manually with provided parameters
- **AD schema limitations**: Complete Terminal Services configuration manually in ADUC
- **Permission errors**: Ensure scripts run with appropriate privileges

### Verification
- Verify PSM service starts successfully
- Test domain account logon to PSM server
- Confirm connection components removed from platform
- Validate CyberArk account objects created correctly

## File Dependencies

Scripts are independent - no file path dependencies between them. Each script contains all necessary configuration within its variable sections.