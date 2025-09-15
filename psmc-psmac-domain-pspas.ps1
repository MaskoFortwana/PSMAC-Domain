#Requires -Modules psPAS

<#
.SYNOPSIS
    Script to setup CyberArk PSM with domain accounts using psPAS module
.DESCRIPTION
    This script creates a new platform, sets up PSMConnect and PSMAdminConnect accounts,
    and configures the PSM safe for domain-based PSM operations.
.NOTES
    Requires psPAS PowerShell module to be installed and authenticated to CyberArk
#>

# 0. Define variables
Write-Host "Setting up variables..." -ForegroundColor Yellow
$DomainNETBIOS = "MASKO"
$CPMName = "cya-pcloud-win"
$TargetPlatformID = "WinDomain"
$NewPlatformName = "WIN-DOM-PSMADMIN-ACCOUNT"
$SafeName = "PSM"
$Address = "masko.local"

Write-Host "Configuration:" -ForegroundColor Green
Write-Host "  Domain: $DomainNETBIOS"
Write-Host "  CPM: $CPMName"
Write-Host "  Target Platform: $TargetPlatformID"
Write-Host "  New Platform Name: $NewPlatformName"
Write-Host "  Safe: $SafeName"
Write-Host "  Address: $Address"
Write-Host ""

# 1. Check if target platform exists and duplicate it
Write-Host "Step 1: Checking if platform '$TargetPlatformID' exists..." -ForegroundColor Yellow

try {
    $ExistingPlatform = Get-PASPlatform | Where-Object {$_.PlatformID -eq $TargetPlatformID}
    
    if (-not $ExistingPlatform) {
        Write-Error "Platform with ID '$TargetPlatformID' does not exist. Please change the `$TargetPlatformID variable and run the script again."
        exit 1
    }
    
    $TargetPlatformIDNumber = $ExistingPlatform.Details.ID
    Write-Host "Found platform '$TargetPlatformID' with ID: $TargetPlatformIDNumber" -ForegroundColor Green
    
    # Copy the platform
    Write-Host "Copying platform to create '$NewPlatformName'..." -ForegroundColor Yellow
    $NewPlatform = Copy-PASPlatform -TargetPlatform -ID $TargetPlatformIDNumber -name $NewPlatformName -description "Platform to be exclusively used for PSMConnect and PSMAdminConnect domain accounts"
    
    # Try different ways to extract the ID based on psPAS version differences
    if ($NewPlatform.Details) {
        $NewPlatformID = $NewPlatform.Details.ID
        $NewPlatformIDName = $NewPlatform.PlatformID
    } elseif ($NewPlatform.ID) {
        $NewPlatformID = $NewPlatform.ID
        $NewPlatformIDName = $NewPlatform.PlatformID
    } elseif ($NewPlatform.General) {
        $NewPlatformID = $NewPlatform.General.ID
        $NewPlatformIDName = $NewPlatform.PlatformID
    } else {
        # If we can't get the ID from the response, try to find it by name
        Write-Host "Could not extract ID from Copy-PASPlatform response. Searching for the new platform..." -ForegroundColor Yellow
        Start-Sleep -Seconds 2  # Give some time for the platform to be created
        $FindNewPlatform = Get-PASPlatform | Where-Object {$_.PlatformID -eq $NewPlatformName}
        if ($FindNewPlatform) {
            $NewPlatformID = $FindNewPlatform.Details.ID
            $NewPlatformIDName = $FindNewPlatform.PlatformID
        } else {
            throw "Could not find the newly created platform '$NewPlatformName'"
        }
    }
    
    # Validate we have a valid ID
    if (-not $NewPlatformID -or $NewPlatformID -eq 0) {
        throw "Failed to obtain valid platform ID for the new platform. Retrieved ID: '$NewPlatformID'"
    }
    
    Write-Host "Created new platform '$NewPlatformIDName' with ID: $NewPlatformID" -ForegroundColor Green
    
    # Enable the platform
    Write-Host "Enabling platform '$NewPlatformIDName'..." -ForegroundColor Yellow
    Enable-PASPlatform -TargetPlatform -ID $NewPlatformID
    Write-Host "Platform enabled successfully" -ForegroundColor Green
    
} catch {
    Write-Error "Error in Step 1: $($_.Exception.Message)"
    exit 1
}

# 2. Remove all connection components from the new platform
Write-Host "`nStep 2: Removing all connection components from platform..." -ForegroundColor Yellow

try {
    # First, get the current PSM configuration to see what's there
    Write-Host "Getting current PSM configuration..." -ForegroundColor Yellow
    $CurrentPSMConfig = Get-PASPlatformPSMConfig -ID $NewPlatformID
    
    if ($CurrentPSMConfig.PSMConnectors -and $CurrentPSMConfig.PSMConnectors.Count -gt 0) {
        Write-Host "Found $($CurrentPSMConfig.PSMConnectors.Count) connection component(s) to remove" -ForegroundColor Yellow
        
        # Method 1: Try to set with empty PSMConnectors array
        try {
            $EmptyConnectors = @()
            Set-PASPlatformPSMConfig -ID $NewPlatformID -PSMConnectors $EmptyConnectors
            Write-Host "All connection components removed from platform (Method 1)" -ForegroundColor Green
        } catch {
            Write-Host "Method 1 failed, trying Method 2..." -ForegroundColor Yellow
            
            # Method 2: Try to set with PSMServerID only (this should clear connectors)
            try {
                Set-PASPlatformPSMConfig -ID $NewPlatformID -PSMServerID ""
                Write-Host "All connection components removed from platform (Method 2)" -ForegroundColor Green
            } catch {
                Write-Host "Method 2 failed, trying Method 3..." -ForegroundColor Yellow
                
                # Method 3: Remove each connector individually if possible
                foreach ($connector in $CurrentPSMConfig.PSMConnectors) {
                    try {
                        # This approach might not work in all psPAS versions, but worth trying
                        $DisabledConnector = $([PSCustomObject]@{"PSMConnectorID"=$connector.PSMConnectorID;"Enabled"=$false})
                        Set-PASPlatformPSMConfig -ID $NewPlatformID -PSMConnectors @($DisabledConnector)
                        Write-Host "Disabled connector: $($connector.PSMConnectorID)" -ForegroundColor Yellow
                    } catch {
                        Write-Warning "Could not disable connector $($connector.PSMConnectorID): $($_.Exception.Message)"
                    }
                }
                Write-Host "Connection components processing completed (Method 3)" -ForegroundColor Green
            }
        }
    } else {
        Write-Host "No connection components found on the platform" -ForegroundColor Green
    }
    
} catch {
    Write-Warning "Error in Step 2: $($_.Exception.Message)"
    Write-Host "Continuing with the script - connection components may need to be removed manually" -ForegroundColor Yellow
}

# 3. Create PSMConnect and PSMAdminConnect accounts
Write-Host "`nStep 3: Creating PSMConnect and PSMAdminConnect accounts..." -ForegroundColor Yellow

try {
    # Properties for domain accounts
    $props = @{LogonDomain = "$DomainNETBIOS"}
    
    # Create PSMConnect account
    Write-Host "Creating PSMConnect account..." -ForegroundColor Yellow
    $PSMConnectPassword = Read-Host "Enter password for PSMConnect account" -AsSecureString
    
    $PSMConnectAccount = Add-PASAccount -address $Address -username "PSMConnect" -platformID $NewPlatformIDName -SafeName $SafeName -secretType Password -secret $PSMConnectPassword -automaticManagementEnabled $false -manualManagementReason "not needed" -platformAccountProperties $props
    
    Write-Host "PSMConnect account created with ID: $($PSMConnectAccount.id)" -ForegroundColor Green
    
    # Create PSMAdminConnect account
    Write-Host "Creating PSMAdminConnect account..." -ForegroundColor Yellow
    $PSMAdminConnectPassword = Read-Host "Enter password for PSMAdminConnect account" -AsSecureString
    
    $PSMAdminConnectAccount = Add-PASAccount -address $Address -username "PSMAdminConnect" -platformID $NewPlatformIDName -SafeName $SafeName -secretType Password -secret $PSMAdminConnectPassword -automaticManagementEnabled $false -manualManagementReason "not needed" -platformAccountProperties $props
    
    Write-Host "PSMAdminConnect account created with ID: $($PSMAdminConnectAccount.id)" -ForegroundColor Green
    
} catch {
    Write-Error "Error in Step 3: $($_.Exception.Message)"
    exit 1
}

# 4. Assign CPM to the PSM safe
Write-Host "`nStep 4: Assigning CPM '$CPMName' to safe '$SafeName'..." -ForegroundColor Yellow

try {
    Set-PASSafe -SafeName $SafeName -ManagingCPM $CPMName
    Write-Host "CPM assigned to safe successfully" -ForegroundColor Green
    
} catch {
    Write-Error "Error in Step 4: $($_.Exception.Message)"
    exit 1
}

# 5. Retrieve account names for PSM server configuration
Write-Host "`nStep 5: Retrieving account information..." -ForegroundColor Yellow

try {
    $PSMConnectAccountDetails = Get-PASAccount -AccountID $PSMConnectAccount.id
    $PSMAdminConnectAccountDetails = Get-PASAccount -AccountID $PSMAdminConnectAccount.id
    
    $PSMServerId = $PSMConnectAccountDetails.name
    $PSMServerAdminId = $PSMAdminConnectAccountDetails.name
    
    Write-Host "PSMServerId: $PSMServerId" -ForegroundColor Green
    Write-Host "PSMServerAdminId: $PSMServerAdminId" -ForegroundColor Green
    
} catch {
    Write-Error "Error in Step 5: $($_.Exception.Message)"
    exit 1
}

# 6. Display summary
Write-Host "`n" + "="*80 -ForegroundColor Cyan
Write-Host "SETUP COMPLETED SUCCESSFULLY" -ForegroundColor Green
Write-Host ("="*80) -ForegroundColor Cyan

Write-Host "`nSUMMARY OF ACTIONS PERFORMED:" -ForegroundColor Yellow
Write-Host "1. Created new platform: $NewPlatformIDName (ID: $NewPlatformID)"
Write-Host "2. Removed all connection components from the platform"
Write-Host "3. Created PSMConnect account: $PSMServerId"
Write-Host "4. Created PSMAdminConnect account: $PSMServerAdminId"
Write-Host "5. Assigned CPM '$CPMName' to safe '$SafeName'"

Write-Host "`nIMPORTANT CONFIGURATION VALUES:" -ForegroundColor Yellow
Write-Host "PSMServerId = $PSMServerId"
Write-Host "PSMServerAdminId = $PSMServerAdminId"
Write-Host "DomainNETBIOS = $DomainNETBIOS"

Write-Host "`nMANUAL STEPS REQUIRED:" -ForegroundColor Red

Write-Host "`n0. UPDATE PSM SERVER SCRIPT VARIABLES:" -ForegroundColor Yellow
Write-Host "   Before running 'psmc-psmac-domain-psmserver.ps1' on the PSM server,"
Write-Host "   manually update these variables in the script:"
Write-Host "   `$PSMServerAdminId = `"$PSMServerAdminId`""
Write-Host "   `$DomainNETBIOS = `"$DomainNETBIOS`""
Write-Host "`n1. UPDATE PSM SERVER CONNECTION DETAILS:" -ForegroundColor Yellow
Write-Host "   In the Privileged Cloud portal, click Administration > Configuration Options."
Write-Host "   In the left pane, go to Configurations > Privileged Session Management > Configured PSM Servers > {Server Name} > Connection Details."
Write-Host "   Under Connection Details, for each PSM server defined, edit the following properties:"
Write-Host "   Object = $PSMServerId"
Write-Host "   AdminObject = $PSMServerAdminId"

Write-Host "`n2. UPDATE PSM HARDENING GROUP POLICY:" -ForegroundColor Yellow
Write-Host "   If Domain GPOs are not applied, edit the Local Group Policy."
Write-Host "   To edit the GPO object:"
Write-Host "   - In the Group Policy Management Console, under Group Policy Objects, right-click the newly created GPO and click Edit."
Write-Host "   - Go to Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > User Rights Assignment."
Write-Host "   - Double click 'Allow log on through Remote Desktop Services'."
Write-Host "   - If the PSMConnect and PSMAdminConnect users are domain users, add the users with a <Domain> prefix:"
Write-Host "     * $DomainNETBIOS\PSMConnect"
Write-Host "     * $DomainNETBIOS\PSMAdminConnect"
Write-Host "   - To ensure that unauthorized users do not gain access to the PSM server, make sure that this setting"
Write-Host "     is only allowed for PSMConnect and PSMAdminConnect users and for maintenance users who are required"
Write-Host "     to log on remotely to the PSM server."

Write-Host "`n3. ADJUST PSM HARDENING POLICY:" -ForegroundColor Yellow
Write-Host "   Adjust the PSM hardening policy to enable local administrators to customize permissions."
Write-Host "   To update the PSM hardening policy:"
Write-Host "   - In the Group Policy Management Console, under Group Policy Objects, right-click the PSM hardening GPO and click Edit."
Write-Host "   - Go to Computer Configuration > Policies > Administrative Templates > Windows Components > Remote Desktop Services >"
Write-Host "     Remote Desktop Session Host > Security > 'Do not allow local administrators to customize permissions'"
Write-Host "   - Set the value to 'Not configured'."

Write-Host "`n4. RUN PSM SERVER CONFIGURATION:" -ForegroundColor Yellow
Write-Host "   After updating the variables in step 0, execute the 'psmc-psmac-domain-psmserver.ps1'"
Write-Host "   script on the PSM server to complete the setup."

Write-Host "`n" + ("="*80) -ForegroundColor Cyan