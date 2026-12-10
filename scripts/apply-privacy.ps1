<#
.SYNOPSIS
  Applies the privacy decisions recorded in decisions.md.

.PARAMETER DryRun
  Show what would change. Makes no changes, needs no admin rights.
.PARAMETER Reapply
  Used by the scheduled task after logon: re-applies settings silently, no new backup.
.PARAMETER NoReapplyTask
  Do not install the scheduled task that re-applies settings after Windows updates.

  Undo everything with restore-privacy.ps1 (uses the backup this script creates).
#>
[CmdletBinding()]
param([switch]$DryRun, [switch]$Reapply, [switch]$NoReapplyTask)

$ErrorActionPreference = 'Stop'
$InstallDir = Join-Path $env:ProgramData 'PrivacyHardening'
$TaskName   = 'PrivacyHardening-Reapply'
$script:Backup  = New-Object System.Collections.Generic.List[object]
$script:Stats   = @{ Changed = 0; Unchanged = 0; Failed = 0; Skipped = 0 }
$script:LogLines = New-Object System.Collections.Generic.List[string]

function Log([string]$Msg) {
    $line = '{0:HH:mm:ss} {1}' -f (Get-Date), $Msg
    $script:LogLines.Add($line)
    if (-not $Reapply) { Write-Host $line }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $DryRun -and -not $isAdmin) {
    Write-Error 'Run this script as Administrator (or use -DryRun to preview).'
    exit 1
}

# ------------------------------------------------------------------ helpers
function Set-Reg {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord', [switch]$OnlyIfKeyExists)
    $keyExists = Test-Path -LiteralPath $Path
    if ($OnlyIfKeyExists -and -not $keyExists) { Log "SKIP      $Path\$Name (key not present)"; $script:Stats.Skipped++; return }
    $had = $false; $cur = $null; $kind = $null
    if ($keyExists) {
        try { $k = Get-Item -LiteralPath $Path -ErrorAction Stop }
        catch {
            Log "FAILED    $Path\$Name : cannot read key ($($_.Exception.Message))$(if ($DryRun) { ' - expected without admin rights' })"
            $script:Stats.Failed++; return
        }
        if ($k.GetValueNames() -contains $Name) {
            $had = $true
            $cur = $k.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
            $kind = $k.GetValueKind($Name).ToString()
        }
    }
    $script:Backup.Add([pscustomobject]@{ Type = 'Reg'; Path = $Path; Name = $Name; Existed = $had; Kind = $kind; Data = $cur })
    if ($had -and "$cur" -eq "$Value") { $script:Stats.Unchanged++; return }
    $curTxt = if ($had) { "$cur" } else { '<not set>' }
    if ($DryRun) { Log "WOULD SET $Path\$Name = $Value   (now: $curTxt)"; $script:Stats.Changed++; return }
    try {
        if (-not $keyExists) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
        Log "SET       $Path\$Name = $Value   (was: $curTxt)"
        $script:Stats.Changed++
    } catch {
        Log "FAILED    $Path\$Name : $($_.Exception.Message)"
        $script:Stats.Failed++
    }
}

function Disable-Svc([string]$Name) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path $key)) { Log "SKIP      service $Name (not present)"; $script:Stats.Skipped++; return }
    $start = (Get-ItemProperty -LiteralPath $key -Name Start).Start
    $script:Backup.Add([pscustomobject]@{ Type = 'Service'; Name = $Name; Start = $start })
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($start -eq 4 -and (-not $svc -or $svc.Status -ne 'Running')) { $script:Stats.Unchanged++; return }
    if ($DryRun) { Log "WOULD DISABLE service $Name   (now: Start=$start, $($svc.Status))"; $script:Stats.Changed++; return }
    try {
        if ($svc -and $svc.Status -eq 'Running') { Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue }
        try { Set-Service -Name $Name -StartupType Disabled -ErrorAction Stop }
        catch { Set-ItemProperty -LiteralPath $key -Name Start -Value 4 -ErrorAction Stop }
        Log "DISABLED  service $Name   (was: Start=$start)"
        $script:Stats.Changed++
    } catch {
        Log "FAILED    service $Name : $($_.Exception.Message)"
        $script:Stats.Failed++
    }
}

function Disable-Task([string]$TaskPath, [string]$Pattern) {
    $tasks = @(Get-ScheduledTask -TaskPath $TaskPath -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like $Pattern })
    if ($tasks.Count -eq 0) { Log "SKIP      task $TaskPath$Pattern (not present)"; $script:Stats.Skipped++; return }
    foreach ($t in $tasks) {
        $wasEnabled = ($t.State -ne 'Disabled')
        $script:Backup.Add([pscustomobject]@{ Type = 'Task'; Path = $t.TaskPath; Name = $t.TaskName; Enabled = $wasEnabled })
        if (-not $wasEnabled) { $script:Stats.Unchanged++; continue }
        if ($DryRun) { Log "WOULD DISABLE task $($t.TaskPath)$($t.TaskName)"; $script:Stats.Changed++; continue }
        try {
            Disable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop | Out-Null
            Log "DISABLED  task $($t.TaskPath)$($t.TaskName)"
            $script:Stats.Changed++
        } catch {
            Log "FAILED    task $($t.TaskPath)$($t.TaskName) : $($_.Exception.Message)"
            $script:Stats.Failed++
        }
    }
}

# ------------------------------------------------------------------ restore point
if (-not $DryRun -and -not $Reapply) {
    try {
        Log 'Creating System Restore point...'
        Checkpoint-Computer -Description 'Before privacy hardening' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Log 'Restore point created.'
    } catch { Log "WARN      Could not create restore point ($($_.Exception.Message)). Continuing; registry backup is still made." }
}

$P   = 'HKLM:\SOFTWARE\Policies\Microsoft'
$CDM = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$ADV = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'

# ------------------------------------------------------------------ 1. Services
Log '--- 1. Services'
foreach ($s in 'DiagTrack', 'dmwappushservice', 'WerSvc', 'InventorySvc', 'PcaSvc', 'RetailDemo', 'MapsBroker') { Disable-Svc $s }

# ------------------------------------------------------------------ 2. Scheduled tasks
Log '--- 2. Scheduled tasks'
$AE = '\Microsoft\Windows\Application Experience\'
Disable-Task $AE 'Microsoft Compatibility Appraiser*'
Disable-Task $AE 'MareBackup'
Disable-Task $AE 'PcaPatchDbTask'
Disable-Task $AE 'StartupAppTask'
Disable-Task '\Microsoft\Windows\Customer Experience Improvement Program\' 'Consolidator'
Disable-Task '\Microsoft\Windows\Customer Experience Improvement Program\' 'UsbCeip'
Disable-Task '\Microsoft\Windows\Autochk\' 'Proxy'
Disable-Task '\Microsoft\Windows\Device Information\' 'Device'
Disable-Task '\Microsoft\Windows\Device Information\' 'Device User'
Disable-Task '\Microsoft\Windows\Feedback\Siuf\' 'DmClient'
Disable-Task '\Microsoft\Windows\Feedback\Siuf\' 'DmClientOnScenarioDownload'
Disable-Task '\Microsoft\Windows\Windows Error Reporting\' 'QueueReporting'
Disable-Task '\Microsoft\Windows\Sustainability\' 'SustainabilityTelemetry'
Disable-Task '\Microsoft\Windows\Maps\' 'MapsToastTask'

# ------------------------------------------------------------------ 3. Telemetry policies
Log '--- 3. Telemetry policies'
Set-Reg "$P\Windows\DataCollection" 'AllowTelemetry' 1
Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry' 1
Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'MaxTelemetryAllowed' 1
Set-Reg "$P\Windows\DataCollection" 'AllowDeviceNameInTelemetry' 0
Set-Reg "$P\Windows\DataCollection" 'DoNotShowFeedbackNotifications' 1
Set-Reg "$P\Windows\DataCollection" 'LimitDiagnosticLogCollection' 1
Set-Reg "$P\Windows\DataCollection" 'LimitDumpCollection' 1
Set-Reg "$P\Windows\DataCollection" 'DisableOneSettingsDownloads' 1
Set-Reg "$P\Windows\AppCompat" 'AITEnable' 0
Set-Reg "$P\Windows\AppCompat" 'DisableInventory' 1
Set-Reg "$P\SQMClient\Windows" 'CEIPEnable' 0
Set-Reg "$P\Windows\Windows Error Reporting" 'Disabled' 1
Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\AutoLogger-Diagtrack-Listener' 'Start' 0 -OnlyIfKeyExists
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\SQMLogger' 'Start' 0 -OnlyIfKeyExists
# typing / handwriting learning
Set-Reg "$P\InputPersonalization" 'AllowInputPersonalization' 0
Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1
Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1
Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0
Set-Reg 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0

# ------------------------------------------------------------------ 4. Ads & suggestions
Log '--- 4. Ads & suggestions'
foreach ($n in 'SystemPaneSuggestionsEnabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338393Enabled',
               'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled',   # Start & Settings suggestions
               'SubscribedContent-338389Enabled', 'SoftLandingEnabled',                  # tips & tricks
               'SilentInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'PreInstalledAppsEverEnabled', 'OemPreInstalledAppsEnabled',
               'RotatingLockScreenOverlayEnabled', 'SubscribedContent-338387Enabled',    # lock screen fun facts
               'SubscribedContent-310093Enabled') {                                     # post-update welcome experience
    Set-Reg $CDM $n 0
}
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
Set-Reg $ADV 'ShowSyncProviderNotifications' 0
Set-Reg $ADV 'Start_IrisRecommendations' 0
Set-Reg $ADV 'Start_AccountNotifications' 0
Set-Reg "$P\Windows\CloudContent" 'DisableWindowsConsumerFeatures' 1
Set-Reg "$P\Windows\CloudContent" 'DisableSoftLanding' 1
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent' 'DisableTailoredExperiencesWithDiagnosticData' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
Set-Reg "$P\Windows\AdvertisingInfo" 'DisabledByGroupPolicy' 1
Set-Reg "$P\Dsh" 'AllowNewsAndInterests' 0   # Widgets

# ------------------------------------------------------------------ 5. Activity, search & AI
Log '--- 5. Activity, search & AI'
Set-Reg "$P\Windows\System" 'EnableActivityFeed' 0
Set-Reg "$P\Windows\System" 'PublishUserActivities' 0
Set-Reg "$P\Windows\System" 'UploadUserActivities' 0
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0
Set-Reg "$P\Windows\Windows Search" 'EnableDynamicContentInWSB' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsMSACloudSearchEnabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsAADCloudSearchEnabled' 0
Set-Reg "$P\Windows\Windows Search" 'AllowCloudSearch' 0
Set-Reg "$P\Windows\Windows Search" 'AllowCortana' 0
Set-Reg "$P\Windows\WindowsCopilot" 'TurnOffWindowsCopilot' 1
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
Set-Reg $ADV 'ShowCopilotButton' 0
Set-Reg "$P\Windows\WindowsAI" 'DisableAIDataAnalysis' 1
Set-Reg "$P\Windows\WindowsAI" 'AllowRecallEnablement' 0
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1
Set-Reg "$P\Windows\WindowsAI" 'DisableClickToDo' 1
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 1

# ------------------------------------------------------------------ 6. App permissions
Log '--- 6. App permissions'
$CS = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
foreach ($c in 'appDiagnostics', 'userAccountInformation', 'activity') { Set-Reg "$CS\$c" 'Value' 'Deny' 'String' }

# ------------------------------------------------------------------ 7. Edge & Office
Log '--- 7. Edge & Office'
$E = "$P\Edge"
Set-Reg $E 'DiagnosticData' 0
Set-Reg $E 'UserFeedbackAllowed' 0
Set-Reg $E 'PersonalizationReportingEnabled' 0
Set-Reg $E 'SpotlightExperiencesAndRecommendationsEnabled' 0
Set-Reg $E 'ShowRecommendationsEnabled' 0
Set-Reg $E 'EdgeShoppingAssistantEnabled' 0
Set-Reg $E 'StartupBoostEnabled' 0
Set-Reg $E 'BackgroundModeEnabled' 0
Set-Reg $E 'HubsSidebarEnabled' 0
Set-Reg $E 'ConfigureDoNotTrack' 1
$O = 'HKCU:\Software\Policies\Microsoft\office'
Set-Reg "$O\common\clienttelemetry" 'SendTelemetry' 3
Set-Reg "$O\common\clienttelemetry" 'DisableTelemetry' 1
Set-Reg "$O\16.0\common" 'qmenable' 0
Set-Reg "$O\16.0\common" 'sendcustomerdata' 0
Set-Reg "$O\16.0\common\privacy" 'controllerconnectedservicesenabled' 2

# ------------------------------------------------------------------ backup + reapply task
if (-not $DryRun -and -not $Reapply) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $json  = $script:Backup | ConvertTo-Json -Depth 4
    foreach ($dir in (Join-Path $PSScriptRoot 'backups'), (Join-Path $InstallDir 'backups')) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Set-Content -Path (Join-Path $dir "backup-$stamp.json") -Value $json -Encoding UTF8
    }
    Log "Backup saved: backups\backup-$stamp.json"

    if (-not $NoReapplyTask) {
        # Locked-down copy so a non-admin process cannot alter what the elevated task runs
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true, $false)
        $inh = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
        $none = [System.Security.AccessControl.PropagationFlags]::None
        foreach ($r in @(@('S-1-5-32-544', 'FullControl'), @('S-1-5-18', 'FullControl'), @('S-1-5-32-545', 'ReadAndExecute'))) {
            $sid = New-Object System.Security.Principal.SecurityIdentifier($r[0])
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sid, $r[1], $inh, $none, 'Allow')))
        }
        Set-Acl -Path $InstallDir -AclObject $acl
        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $InstallDir 'apply-privacy.ps1') -Force

        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstallDir\apply-privacy.ps1`" -Reapply"
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
        Register-ScheduledTask -TaskName $TaskName -TaskPath '\' -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
            -Description 'Re-applies privacy settings at logon in case Windows updates reset them. Remove with restore-privacy.ps1.' -Force | Out-Null
        Log "Scheduled task '$TaskName' installed (runs at each logon)."
    }
}

$summary = "SUMMARY: changed=$($script:Stats.Changed) unchanged=$($script:Stats.Unchanged) skipped=$($script:Stats.Skipped) failed=$($script:Stats.Failed)" + $(if ($DryRun) { '  (DRY RUN - nothing was changed)' } else { '' })
Log $summary
if (-not $DryRun) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Set-Content -Path (Join-Path $InstallDir 'last-run.log') -Value $script:LogLines -Encoding UTF8
}
if (-not $DryRun -and -not $Reapply) { Write-Host "`nRestart the PC (or sign out and back in) for all changes to take effect." -ForegroundColor Yellow }
