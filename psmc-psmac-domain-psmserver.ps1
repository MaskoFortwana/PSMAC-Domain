<#
.SYNOPSIS
    Script to configure CyberArk PSM server for domain accounts
.DESCRIPTION
    This script configures the PSM server to use domain PSMConnect and PSMAdminConnect accounts.
    It should be executed on the PSM server after running psmc-psmac-domain-pspas.ps1
.NOTES
    This script must be run on the PSM server with administrative privileges
#>

# Check if running as administrator
if (-NOT ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Error "This script must be run as Administrator. Please restart PowerShell as Administrator and try again."
    exit 1
}

# Variables - these will be updated manually before execution
# Update these values with the ones provided by psmc-psmac-domain-pspas.ps1:
$PSMServerAdminId = "##PSMServerAdminId##"  # Replace with actual PSMServerAdminId
$DomainNETBIOS = "##DomainNETBIOS##"        # Replace with actual DomainNETBIOS

# For testing purposes only (comment out the lines above and uncomment below):
# $PSMServerAdminId = "Operating System-WIN-DOM-PSMADMIN-ACCOUNT-masko.local-PSMAdminConnect"
# $DomainNETBIOS = "MASKO"

$PSMConnectUser = "PSMConnect"
$PSMAdminConnectUser = "PSMAdminConnect"

Write-Host "PSM Server Configuration Script" -ForegroundColor Cyan
Write-Host "===============================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Configuration values:" -ForegroundColor Yellow
Write-Host "  PSMServerAdminId: $PSMServerAdminId"
Write-Host "  Domain: $DomainNETBIOS"
Write-Host "  PSMConnect User: $PSMConnectUser"
Write-Host "  PSMAdminConnect User: $PSMAdminConnectUser"
Write-Host ""

# Verify that placeholders have been replaced
if ($PSMServerAdminId -eq "##PSMServerAdminId##" -or $DomainNETBIOS -eq "##DomainNETBIOS##") {
    Write-Error "Script placeholders have not been updated. Please run psmc-psmac-domain-pspas.ps1 first or uncomment the test variables."
    exit 1
}

# 1. Edit basic_psm.ini file
Write-Host "Step 1: Updating basic_psm.ini file..." -ForegroundColor Yellow

$PSMIniPath = "C:\Program Files (x86)\Cyberark\PSM\basic_psm.ini"

if (-not (Test-Path $PSMIniPath)) {
    Write-Error "PSM ini file not found at: $PSMIniPath"
    exit 1
}

try {
    # Backup the original file
    $BackupPath = "$PSMIniPath.backup.$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item $PSMIniPath $BackupPath
    Write-Host "  Created backup: $BackupPath" -ForegroundColor Green
    
    # Read the file content as raw bytes to preserve encoding
    $OriginalContent = Get-Content $PSMIniPath -Raw
    
    # Use regex to replace the PSMServerAdminId line while preserving format
    $PSMServerAdminIdPattern = '(PSMServerAdminId\s*=\s*")([^"]*)(")'
    
    if ($OriginalContent -match $PSMServerAdminIdPattern) {
        # Replace the value while keeping the original format and quotes
        $UpdatedContent = $OriginalContent -replace $PSMServerAdminIdPattern, "`$1$PSMServerAdminId`$3"
        Write-Host "  Updated PSMServerAdminId to: $PSMServerAdminId" -ForegroundColor Green
        
        # Write back with the same encoding (no BOM, ANSI/ASCII)
        [System.IO.File]::WriteAllText($PSMIniPath, $UpdatedContent, [System.Text.Encoding]::Default)
        
    } else {
        Write-Warning "PSMServerAdminId line not found in expected format in ini file."
        Write-Host "  Current content preview:" -ForegroundColor Gray
        $OriginalContent.Split("`n") | Where-Object {$_ -match "PSMServerAdminId"} | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
        
        # If not found, try to add it after PSMServerId line
        if ($OriginalContent -match '(PSMServerId\s*=\s*"[^"]*"\s*)(\r?\n)') {
            $UpdatedContent = $OriginalContent -replace '(PSMServerId\s*=\s*"[^"]*")(\s*\r?\n)', "`$1`$2PSMServerAdminId=`"$PSMServerAdminId`"`$2"
            [System.IO.File]::WriteAllText($PSMIniPath, $UpdatedContent, [System.Text.Encoding]::Default)
            Write-Host "  Added PSMServerAdminId after PSMServerId line" -ForegroundColor Green
        } else {
            throw "Could not find PSMServerId line to add PSMServerAdminId after"
        }
    }
    
    # Verify the change was made correctly
    Write-Host "  Verifying file update..." -ForegroundColor Yellow
    $VerifyContent = Get-Content $PSMIniPath -Raw
    if ($VerifyContent -match "PSMServerAdminId\s*=\s*`"$([regex]::Escape($PSMServerAdminId))`"") {
        Write-Host "  File update verified successfully" -ForegroundColor Green
    } else {
        Write-Warning "File update verification failed. Check the file manually."
    }
    
    # Restart PSM service
    Write-Host "  Restarting CyberArk Privileged Session Manager service..." -ForegroundColor Yellow
    Restart-Service 'CyberArk Privileged Session Manager' -Force
    Write-Host "  Service restarted successfully" -ForegroundColor Green
    
} catch {
    Write-Error "Error updating basic_psm.ini: $($_.Exception.Message)"
    exit 1
}

# 2. Run hardening scripts
Write-Host "`nStep 2: Running PSM hardening scripts..." -ForegroundColor Yellow

$HardeningPath = "C:\Program Files (x86)\CyberArk\PSM\Hardening"

if (-not (Test-Path $HardeningPath)) {
    Write-Error "Hardening directory not found at: $HardeningPath"
    exit 1
}

try {
    Push-Location $HardeningPath
    
    # Run PSM Hardening script
    Write-Host "  Running PSMHardening.ps1..." -ForegroundColor Yellow
    
    # Try different approaches to run the hardening script
    try {
        # Method 1: Direct execution with splatting
        $HardeningArgs = @{
            connectionUserName = $PSMConnectUser
            connectionUserDomain = $DomainNETBIOS
            connectionAdminUserName = $PSMAdminConnectUser
            connectionAdminUserDomain = $DomainNETBIOS
        }
        
        & ".\PSMHardening.ps1" @HardeningArgs
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  PSMHardening.ps1 completed successfully" -ForegroundColor Green
        } else {
            Write-Warning "PSMHardening.ps1 completed with exit code: $LASTEXITCODE"
        }
        
    } catch {
        Write-Host "  Method 1 failed, trying Method 2..." -ForegroundColor Yellow
        
        # Method 2: String-based execution
        try {
            $HardeningCmd = ".\PSMHardening.ps1 -connectionUserName '$PSMConnectUser' -connectionUserDomain '$DomainNETBIOS' -connectionAdminUserName '$PSMAdminConnectUser' -connectionAdminUserDomain '$DomainNETBIOS'"
            Invoke-Expression $HardeningCmd
            
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  PSMHardening.ps1 completed successfully (Method 2)" -ForegroundColor Green
            } else {
                Write-Warning "PSMHardening.ps1 completed with exit code: $LASTEXITCODE (Method 2)"
            }
            
        } catch {
            Write-Warning "Both methods failed for PSMHardening.ps1: $($_.Exception.Message)"
            Write-Host "  You may need to run PSMHardening.ps1 manually with these parameters:" -ForegroundColor Yellow
            Write-Host "    -connectionUserName '$PSMConnectUser'" -ForegroundColor Gray
            Write-Host "    -connectionUserDomain '$DomainNETBIOS'" -ForegroundColor Gray
            Write-Host "    -connectionAdminUserName '$PSMAdminConnectUser'" -ForegroundColor Gray
            Write-Host "    -connectionAdminUserDomain '$DomainNETBIOS'" -ForegroundColor Gray
        }
    }
    
    # Run AppLocker configuration script
    Write-Host "  Running PSMConfigureAppLocker.ps1..." -ForegroundColor Yellow
    
    try {
        # Method 1: Direct execution with splatting
        $AppLockerArgs = @{
            connectionUserName = $PSMConnectUser
            connectionUserDomain = $DomainNETBIOS
            connectionAdminUserName = $PSMAdminConnectUser
            connectionAdminUserDomain = $DomainNETBIOS
        }
        
        & ".\PSMConfigureAppLocker.ps1" @AppLockerArgs
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  PSMConfigureAppLocker.ps1 completed successfully" -ForegroundColor Green
        } else {
            Write-Warning "PSMConfigureAppLocker.ps1 completed with exit code: $LASTEXITCODE"
        }
        
    } catch {
        Write-Host "  Method 1 failed, trying Method 2..." -ForegroundColor Yellow
        
        # Method 2: String-based execution
        try {
            $AppLockerCmd = ".\PSMConfigureAppLocker.ps1 -connectionUserName '$PSMConnectUser' -connectionUserDomain '$DomainNETBIOS' -connectionAdminUserName '$PSMAdminConnectUser' -connectionAdminUserDomain '$DomainNETBIOS'"
            Invoke-Expression $AppLockerCmd
            
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  PSMConfigureAppLocker.ps1 completed successfully (Method 2)" -ForegroundColor Green
            } else {
                Write-Warning "PSMConfigureAppLocker.ps1 completed with exit code: $LASTEXITCODE (Method 2)"
            }
            
        } catch {
            Write-Warning "Both methods failed for PSMConfigureAppLocker.ps1: $($_.Exception.Message)"
            Write-Host "  You may need to run PSMConfigureAppLocker.ps1 manually with these parameters:" -ForegroundColor Yellow
            Write-Host "    -connectionUserName '$PSMConnectUser'" -ForegroundColor Gray
            Write-Host "    -connectionUserDomain '$DomainNETBIOS'" -ForegroundColor Gray
            Write-Host "    -connectionAdminUserName '$PSMAdminConnectUser'" -ForegroundColor Gray
            Write-Host "    -connectionAdminUserDomain '$DomainNETBIOS'" -ForegroundColor Gray
        }
    }
    
} catch {
    Write-Warning "Error running hardening scripts: $($_.Exception.Message)"
} finally {
    # Return to original location
    Pop-Location
}

# 3. Add domain users to Remote Desktop Users group
Write-Host "`nStep 3: Managing Remote Desktop Users group..." -ForegroundColor Yellow

try {
    # Add domain users to Remote Desktop Users group
    $DomainPSMConnect = "$DomainNETBIOS\$PSMConnectUser"
    $DomainPSMAdminConnect = "$DomainNETBIOS\$PSMAdminConnectUser"
    
    Write-Host "  Adding $DomainPSMConnect to Remote Desktop Users group..." -ForegroundColor Yellow
    Add-LocalGroupMember -Group "Remote Desktop Users" -Member $DomainPSMConnect -ErrorAction SilentlyContinue
    
    Write-Host "  Adding $DomainPSMAdminConnect to Remote Desktop Users group..." -ForegroundColor Yellow
    Add-LocalGroupMember -Group "Remote Desktop Users" -Member $DomainPSMAdminConnect -ErrorAction SilentlyContinue
    
    Write-Host "  Domain users added to Remote Desktop Users group" -ForegroundColor Green
    
    # Ask about removing local users
    $RemoveLocal = Read-Host "`n  Do you want to remove local PSMConnect and PSMAdminConnect users from Remote Desktop Users group? (y/N)"
    
    if ($RemoveLocal -eq 'y' -or $RemoveLocal -eq 'Y') {
        try {
            Write-Host "  Removing local PSMConnect from Remote Desktop Users group..." -ForegroundColor Yellow
            Remove-LocalGroupMember -Group "Remote Desktop Users" -Member $PSMConnectUser -ErrorAction SilentlyContinue
            
            Write-Host "  Removing local PSMAdminConnect from Remote Desktop Users group..." -ForegroundColor Yellow
            Remove-LocalGroupMember -Group "Remote Desktop Users" -Member $PSMAdminConnectUser -ErrorAction SilentlyContinue
            
            Write-Host "  Local users removed from Remote Desktop Users group" -ForegroundColor Green
        } catch {
            Write-Warning "Could not remove local users: $($_.Exception.Message)"
        }
    }
    
} catch {
    Write-Warning "Error managing Remote Desktop Users group: $($_.Exception.Message)"
}

# 4. Delete registry key
Write-Host "`nStep 4: Removing Terminal Services registry key..." -ForegroundColor Yellow

try {
    $RegistryPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services"
    $ValueName = "fWritableTSCCPermTab"
    
    if (Test-Path $RegistryPath) {
        $RegValue = Get-ItemProperty -Path $RegistryPath -Name $ValueName -ErrorAction SilentlyContinue
        if ($RegValue) {
            Remove-ItemProperty -Path $RegistryPath -Name $ValueName -Force
            Write-Host "  Registry key $ValueName removed successfully" -ForegroundColor Green
        } else {
            Write-Host "  Registry key $ValueName not found (already removed or not present)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  Registry path not found (key may not exist)" -ForegroundColor Yellow
    }
    
} catch {
    Write-Warning "Error removing registry key: $($_.Exception.Message)"
}

# 5. Run WMIC commands for Terminal Services permissions
Write-Host "`nStep 5: Configuring Terminal Services permissions..." -ForegroundColor Yellow

try {
    $DomainUser = "$DomainNETBIOS\$PSMAdminConnectUser"
    
    # Add account
    Write-Host "  Adding Terminal Services account permissions..." -ForegroundColor Yellow
    $AddAccountCmd = "wmic.exe /namespace:\\root\CIMV2\TerminalServices PATH Win32_TSPermissionsSetting WHERE (TerminalName=`"RDP-Tcp`") CALL AddAccount `"$DomainUser`",0"
    
    Write-Host "  Executing: $AddAccountCmd" -ForegroundColor Gray
    $AddResult = cmd.exe /c $AddAccountCmd
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  Account permissions added successfully" -ForegroundColor Green
    } else {
        Write-Warning "Add account command completed with exit code: $LASTEXITCODE"
        Write-Host "  Output: $AddResult" -ForegroundColor Gray
    }
    
    # Modify permissions
    Write-Host "  Modifying Terminal Services permissions..." -ForegroundColor Yellow
    $ModifyPermCmd = "wmic.exe /namespace:\\root\cimv2\TerminalServices PATH Win32_TSAccount WHERE `"TerminalName='RDP-Tcp' AND AccountName='$DomainNETBIOS\\$PSMAdminConnectUser'`" CALL ModifyPermissions TRUE,4"
    
    Write-Host "  Executing: $ModifyPermCmd" -ForegroundColor Gray
    $ModifyResult = cmd.exe /c $ModifyPermCmd
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  Permissions modified successfully" -ForegroundColor Green
    } else {
        Write-Warning "Modify permissions command completed with exit code: $LASTEXITCODE"
        Write-Host "  Output: $ModifyResult" -ForegroundColor Gray
    }
    
} catch {
    Write-Warning "Error configuring Terminal Services permissions: $($_.Exception.Message)"
}

Write-Host "`n" + "="*80 -ForegroundColor Cyan
Write-Host "PSM SERVER CONFIGURATION COMPLETED" -ForegroundColor Green
Write-Host "="*80 -ForegroundColor Cyan
Write-Host ""
Write-Host "SUMMARY OF ACTIONS PERFORMED:" -ForegroundColor Yellow
Write-Host "1. Updated basic_psm.ini with PSMServerAdminId: $PSMServerAdminId"
Write-Host "2. Restarted CyberArk Privileged Session Manager service"
Write-Host "3. Executed PSMHardening.ps1 for domain users"
Write-Host "4. Executed PSMConfigureAppLocker.ps1 for domain users"
Write-Host "5. Added domain users to Remote Desktop Users group"
Write-Host "6. Removed Terminal Services registry key (if present)"
Write-Host "7. Configured Terminal Services permissions for domain users"
Write-Host ""
Write-Host "IMPORTANT: Remember to restart the server, you will be prompted to do so." -ForegroundColor Red
Write-Host "="*80 -ForegroundColor Cyan

# 6. Ask for server restart confirmation
Write-Host "`nStep 6: Server restart required..." -ForegroundColor Yellow
Write-Host "The server needs to be restarted to complete the PSM configuration." -ForegroundColor Yellow

$RestartConfirm = Read-Host "Do you want to restart the server now? (y/N)"

if ($RestartConfirm -eq 'y' -or $RestartConfirm -eq 'Y') {
    Write-Host "Restarting server in 5 seconds..." -ForegroundColor Red
    Write-Host "Press Ctrl+C to cancel the restart" -ForegroundColor Yellow
    
    Start-Sleep -Seconds 5
    
    Write-Host "Restarting server now..." -ForegroundColor Red
    Restart-Computer -Force
} else {
    Write-Host "Server restart cancelled. Please restart the server manually to complete the configuration." -ForegroundColor Yellow
}

