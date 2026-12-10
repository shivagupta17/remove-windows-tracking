<#
.SYNOPSIS
  Applies Windows privacy/anti-tracking settings with backups and one-click undo.

.PARAMETER Interactive
  Prompts you category-by-category so you can choose what to disable or keep.
.PARAMETER ConfigFile
  Path to a JSON config file specifying which items to enable/disable.
.PARAMETER DryRun
  Show what would change. Makes no changes, needs no admin rights.
.PARAMETER Reapply
  Used by the scheduled task after logon: re-applies saved config silently.
.PARAMETER NoReapplyTask
  Do not install the scheduled task that re-applies settings after Windows updates.

  Undo everything with restore-privacy.ps1 (uses the backup this script creates).
#>
[CmdletBinding()]
param(
    [switch]$Interactive,
    [string]$ConfigFile,
    [switch]$DryRun,
    [switch]$Reapply,
    [switch]$NoReapplyTask
)

$ErrorActionPreference = 'Stop'
$InstallDir = Join-Path $env:ProgramData 'PrivacyHardening'
$TaskName   = 'PrivacyHardening-Reapply'
$script:Backup   = New-Object System.Collections.Generic.List[object]
$script:Stats    = @{ Changed = 0; Unchanged = 0; Failed = 0; Skipped = 0 }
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

# ------------------------------------------------------------------ config & interactive prompts
function Get-DefaultConfig {
    return [ordered]@{
        Services = [ordered]@{
            DiagTrack        = $true
            dmwappushservice = $true
            WerSvc           = $true
            InventorySvc     = $true
            PcaSvc           = $true
            RetailDemo       = $true
            MapsBroker       = $true
            diagsvc          = $false
            lfsvc            = $false
            CDPSvc           = $false
            OneSyncSvc       = $false
        }
        Tasks = [ordered]@{
            TelemetryTasks = $true
        }
        Telemetry = [ordered]@{
            CorePolicies     = $true
            TypingAndInking  = $true
        }
        Ads = [ordered]@{
            SuggestionsAndAds = $true
            Widgets           = $true
        }
        ActivityAndAI = [ordered]@{
            ActivityHistory   = $true
            BingSearch        = $true
            CloudSearch       = $true
            Cortana           = $true
            Copilot           = $true
            Recall            = $true
            ClickToDo         = $true
            LocalSearchHistory = $false
        }
        Permissions = [ordered]@{
            AppDiagnostics    = $true
            AccountInfo       = $true
            MotionActivity    = $true
            Location          = $false
            FindMyDevice      = $false
            ContactsAndMail   = $false
            Notifications     = $false
            SettingsSync      = $false
        }
        Apps = [ordered]@{
            Edge              = $true
            Office            = $true
        }
        InstallReapplyTask = (-not $NoReapplyTask)
    }
}

function Ask-YesNo([string]$Prompt, [bool]$DefaultYes = $true) {
    $hint = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }
    while ($true) {
        $ans = Read-Host "$Prompt $hint"
        if ([string]::IsNullOrWhiteSpace($ans)) { return $DefaultYes }
        if ($ans -match '^(y|yes)$') { return $true }
        if ($ans -match '^(n|no)$')  { return $false }
        Write-Host 'Please answer y or n.' -ForegroundColor Yellow
    }
}

function Ask-CategoryMode([string]$Title, [string]$Summary) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    Write-Host $Summary
    while ($true) {
        $ans = Read-Host 'Choose: [R] Recommended  [C] Customize each item  [S] Skip category (Enter = Recommended)'
        if ([string]::IsNullOrWhiteSpace($ans) -or $ans -match '^r$') { return 'R' }
        if ($ans -match '^c$') { return 'C' }
        if ($ans -match '^s$') { return 'S' }
    }
}

function Run-InteractiveWizard($cfg) {
    Write-Host "`nWindows Privacy & Anti-Tracking Setup" -ForegroundColor Green
    Write-Host 'Choose what to disable. Security features (Defender, SmartScreen) are left alone.' -ForegroundColor Gray

    # 1. Services
    $m = Ask-CategoryMode '1. Telemetry Services' `
        'Recommended: Disable DiagTrack, dmwappushservice, WerSvc, InventorySvc, PcaSvc, RetailDemo, MapsBroker. Keeps Geolocation, Phone Link (CDPSvc), Mail sync (OneSyncSvc).'
    if ($m -eq 'S') {
        foreach ($k in @($cfg.Services.Keys)) { $cfg.Services[$k] = $false }
    } elseif ($m -eq 'C') {
        $svcDesc = [ordered]@{
            DiagTrack        = 'DiagTrack (main telemetry upload service)'
            dmwappushservice = 'dmwappushservice (telemetry/MDM push routing)'
            WerSvc           = 'WerSvc (Windows Error Reporting)'
            InventorySvc     = 'InventorySvc (installed app/hardware inventory)'
            PcaSvc           = 'PcaSvc (Program Compatibility Assistant)'
            RetailDemo       = 'RetailDemo (store demo mode)'
            MapsBroker       = 'MapsBroker (offline map downloads)'
            diagsvc          = 'diagsvc (support troubleshooter diagnostics)'
            lfsvc            = 'lfsvc (Geolocation - BREAKS auto time zone, Weather, Find My Device)'
            CDPSvc           = 'CDPSvc/CDPUserSvc (Connected Devices - BREAKS Phone Link & Nearby Share)'
            OneSyncSvc       = 'OneSyncSvc (Sync Host - BREAKS built-in Mail/Calendar sync)'
        }
        foreach ($k in $svcDesc.Keys) { $cfg.Services[$k] = Ask-YesNo "  Disable $($svcDesc[$k])?" $cfg.Services[$k] }
    }

    # 2. Scheduled tasks
    $m = Ask-CategoryMode '2. Telemetry Scheduled Tasks' `
        'Recommended: Disable Compatibility Appraiser, CEIP, Feedback/Siuf, Error Reporting queue, SustainabilityTelemetry, etc. Keeps SdbinstMergeDbTask & CloudExperienceHost.'
    if ($m -eq 'S') { $cfg.Tasks.TelemetryTasks = $false }
    elseif ($m -eq 'C') { $cfg.Tasks.TelemetryTasks = Ask-YesNo '  Disable telemetry scheduled tasks?' $true }

    # 3. Telemetry policies
    $m = Ask-CategoryMode '3. Telemetry Policies & ETW Loggers' `
        'Recommended: Lock diagnostic data to minimum (Required), block CEIP/AIT/Inventory/OneSettings/WER, disable typing & handwriting learning.'
    if ($m -eq 'S') {
        $cfg.Telemetry.CorePolicies = $false; $cfg.Telemetry.TypingAndInking = $false
    } elseif ($m -eq 'C') {
        $cfg.Telemetry.CorePolicies    = Ask-YesNo '  Apply core telemetry policies & disable ETW autologgers?' $true
        $cfg.Telemetry.TypingAndInking = Ask-YesNo '  Restrict typing & handwriting personalization?' $true
    }

    # 4. Ads & suggestions
    $m = Ask-CategoryMode '4. Ads, Suggestions & Widgets' `
        'Recommended: Turn off Start/Settings suggestions, tips, silent app installs, lock screen ads, Explorer ads, Advertising ID, and Widgets.'
    if ($m -eq 'S') {
        $cfg.Ads.SuggestionsAndAds = $false; $cfg.Ads.Widgets = $false
    } elseif ($m -eq 'C') {
        $cfg.Ads.SuggestionsAndAds = Ask-YesNo '  Turn off Start/Settings/Explorer ads, tips, and silent app installs?' $true
        $cfg.Ads.Widgets           = Ask-YesNo '  Attempt to turn off Widgets via policy? (Win11 UCPD may require Settings toggle)' $true
    }

    # 5. Activity, search & AI
    $m = Ask-CategoryMode '5. Activity History, Search & AI' `
        'Recommended: Turn off Activity History, Bing web search in Start, Cloud search, Cortana, Copilot, Recall, Click to Do. Keeps local device search history.'
    if ($m -eq 'S') {
        foreach ($k in @($cfg.ActivityAndAI.Keys)) { $cfg.ActivityAndAI[$k] = $false }
    } elseif ($m -eq 'C') {
        $cfg.ActivityAndAI.ActivityHistory    = Ask-YesNo '  Disable Activity History publishing/upload?' $true
        $cfg.ActivityAndAI.BingSearch         = Ask-YesNo '  Disable Bing web search & highlights in Start?' $true
        $cfg.ActivityAndAI.CloudSearch        = Ask-YesNo '  Disable Cloud content search (OneDrive/Outlook in Start)?' $true
        $cfg.ActivityAndAI.Cortana            = Ask-YesNo '  Block Cortana?' $true
        $cfg.ActivityAndAI.Copilot            = Ask-YesNo '  Block Windows Copilot?' $true
        $cfg.ActivityAndAI.Recall             = Ask-YesNo '  Block Windows Recall snapshots?' $true
        $cfg.ActivityAndAI.ClickToDo          = Ask-YesNo '  Disable Click to Do?' $true
        $cfg.ActivityAndAI.LocalSearchHistory = Ask-YesNo '  Disable local device search history?' $false
    }

    # 6. App permissions & sync
    $m = Ask-CategoryMode '6. App Permissions & Sync' `
        'Recommended: Deny app diagnostics, account info, and motion activity. Keeps Location, Find My Device, Contacts/Mail, Notifications, and Settings sync.'
    if ($m -eq 'S') {
        foreach ($k in @($cfg.Permissions.Keys)) { $cfg.Permissions[$k] = $false }
    } elseif ($m -eq 'C') {
        $cfg.Permissions.AppDiagnostics  = Ask-YesNo '  Deny apps reading other apps diagnostics?' $true
        $cfg.Permissions.AccountInfo     = Ask-YesNo '  Deny apps reading account name/email?' $true
        $cfg.Permissions.MotionActivity  = Ask-YesNo '  Deny apps reading motion/activity sensors?' $true
        $cfg.Permissions.Location        = Ask-YesNo '  Deny Location access? (Breaks Weather, Maps, Find My Device)' $false
        $cfg.Permissions.FindMyDevice    = Ask-YesNo '  Disable Find My Device location sync? (Not recommended on laptops)' $false
        $cfg.Permissions.ContactsAndMail = Ask-YesNo '  Deny Contacts/Calendar/Email/Call history access?' $false
        $cfg.Permissions.Notifications   = Ask-YesNo '  Deny Notification access? (Breaks Phone Link mirroring)' $false
        $cfg.Permissions.SettingsSync    = Ask-YesNo '  Disable Windows Settings sync?' $false
    }

    # 7. Edge & Office
    $m = Ask-CategoryMode '7. Microsoft Edge & Office' `
        'Recommended: Disable Edge telemetry/shopping/sidebar/background mode (Edge will show "managed by your organization") and Office telemetry/optional connected experiences.'
    if ($m -eq 'S') {
        $cfg.Apps.Edge = $false; $cfg.Apps.Office = $false
    } elseif ($m -eq 'C') {
        $cfg.Apps.Edge   = Ask-YesNo '  Apply Edge privacy policies?' $true
        $cfg.Apps.Office = Ask-YesNo '  Apply Office telemetry & optional connected experiences policies?' $true
    }

    # 8. Reapply task
    if (-not $NoReapplyTask) {
        Write-Host "`n=== 8. Update Protection ===" -ForegroundColor Cyan
        $cfg.InstallReapplyTask = Ask-YesNo 'Install logon task to re-apply your choices if Windows updates reset them?' $true
    }
    return $cfg
}

$cfg = Get-DefaultConfig
$savedCfgPath = Join-Path $InstallDir 'config.json'
if ($Reapply -and (Test-Path $savedCfgPath)) {
    $cfg = Get-Content -Raw $savedCfgPath | ConvertFrom-Json
} elseif ($ConfigFile) {
    if (-not (Test-Path $ConfigFile)) { Write-Error "ConfigFile not found: $ConfigFile"; exit 1 }
    $cfg = Get-Content -Raw $ConfigFile | ConvertFrom-Json
} elseif ($Interactive) {
    $cfg = Run-InteractiveWizard $cfg
    if (-not (Ask-YesNo "`nProceed with applying these choices$(if ($DryRun) { ' (Dry Run)' })?" $true)) {
        Write-Host 'Cancelled. No changes made.'
        exit 0
    }
}
if ($NoReapplyTask) { $cfg.InstallReapplyTask = $false }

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
foreach ($svcName in @('DiagTrack','dmwappushservice','WerSvc','InventorySvc','PcaSvc','RetailDemo','MapsBroker','diagsvc','lfsvc','OneSyncSvc')) {
    if ($cfg.Services.$svcName) { Disable-Svc $svcName }
}
if ($cfg.Services.CDPSvc) {
    Disable-Svc 'CDPSvc'
    Disable-Svc 'CDPUserSvc'
}

# ------------------------------------------------------------------ 2. Scheduled tasks
Log '--- 2. Scheduled tasks'
if ($cfg.Tasks.TelemetryTasks) {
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
}

# ------------------------------------------------------------------ 3. Telemetry policies
Log '--- 3. Telemetry policies'
if ($cfg.Telemetry.CorePolicies) {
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
}
if ($cfg.Telemetry.TypingAndInking) {
    Set-Reg "$P\InputPersonalization" 'AllowInputPersonalization' 0
    Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1
    Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1
    Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0
    Set-Reg 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0
}

# ------------------------------------------------------------------ 4. Ads & suggestions
Log '--- 4. Ads & suggestions'
if ($cfg.Ads.SuggestionsAndAds) {
    foreach ($n in 'SystemPaneSuggestionsEnabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338393Enabled',
                   'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled',
                   'SubscribedContent-338389Enabled', 'SoftLandingEnabled',
                   'SilentInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'PreInstalledAppsEverEnabled', 'OemPreInstalledAppsEnabled',
                   'RotatingLockScreenOverlayEnabled', 'SubscribedContent-338387Enabled',
                   'SubscribedContent-310093Enabled') {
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
}
if ($cfg.Ads.Widgets) {
    Set-Reg "$P\Dsh" 'AllowNewsAndInterests' 0
}

# ------------------------------------------------------------------ 5. Activity, search & AI
Log '--- 5. Activity, search & AI'
if ($cfg.ActivityAndAI.ActivityHistory) {
    Set-Reg "$P\Windows\System" 'EnableActivityFeed' 0
    Set-Reg "$P\Windows\System" 'PublishUserActivities' 0
    Set-Reg "$P\Windows\System" 'UploadUserActivities' 0
}
if ($cfg.ActivityAndAI.BingSearch) {
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0
    Set-Reg "$P\Windows\Windows Search" 'EnableDynamicContentInWSB' 0
}
if ($cfg.ActivityAndAI.CloudSearch) {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsMSACloudSearchEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsAADCloudSearchEnabled' 0
    Set-Reg "$P\Windows\Windows Search" 'AllowCloudSearch' 0
}
if ($cfg.ActivityAndAI.LocalSearchHistory) {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDeviceSearchHistoryEnabled' 0
}
if ($cfg.ActivityAndAI.Cortana) {
    Set-Reg "$P\Windows\Windows Search" 'AllowCortana' 0
}
if ($cfg.ActivityAndAI.Copilot) {
    Set-Reg "$P\Windows\WindowsCopilot" 'TurnOffWindowsCopilot' 1
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-Reg $ADV 'ShowCopilotButton' 0
}
if ($cfg.ActivityAndAI.Recall) {
    Set-Reg "$P\Windows\WindowsAI" 'DisableAIDataAnalysis' 1
    Set-Reg "$P\Windows\WindowsAI" 'AllowRecallEnablement' 0
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1
}
if ($cfg.ActivityAndAI.ClickToDo) {
    Set-Reg "$P\Windows\WindowsAI" 'DisableClickToDo' 1
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 1
}

# ------------------------------------------------------------------ 6. App permissions & sync
Log '--- 6. App permissions & sync'
$CS = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
if ($cfg.Permissions.AppDiagnostics)  { Set-Reg "$CS\appDiagnostics" 'Value' 'Deny' 'String' }
if ($cfg.Permissions.AccountInfo)     { Set-Reg "$CS\userAccountInformation" 'Value' 'Deny' 'String' }
if ($cfg.Permissions.MotionActivity)  { Set-Reg "$CS\activity" 'Value' 'Deny' 'String' }
if ($cfg.Permissions.Location)        { Set-Reg "$CS\location" 'Value' 'Deny' 'String' }
if ($cfg.Permissions.FindMyDevice)    { Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice' 'AllowFindMyDevice' 0 }
if ($cfg.Permissions.ContactsAndMail) {
    foreach ($c in 'contacts','appointments','email','phoneCallHistory') { Set-Reg "$CS\$c" 'Value' 'Deny' 'String' }
}
if ($cfg.Permissions.Notifications)   { Set-Reg "$CS\userNotificationListener" 'Value' 'Deny' 'String' }
if ($cfg.Permissions.SettingsSync)    { Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync' 'SyncPolicy' 5 }

# ------------------------------------------------------------------ 7. Edge & Office
Log '--- 7. Edge & Office'
if ($cfg.Apps.Edge) {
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
}
if ($cfg.Apps.Office) {
    $O = 'HKCU:\Software\Policies\Microsoft\office'
    Set-Reg "$O\common\clienttelemetry" 'SendTelemetry' 3
    Set-Reg "$O\common\clienttelemetry" 'DisableTelemetry' 1
    Set-Reg "$O\16.0\common" 'qmenable' 0
    Set-Reg "$O\16.0\common" 'sendcustomerdata' 0
    Set-Reg "$O\16.0\common\privacy" 'controllerconnectedservicesenabled' 2
}

# ------------------------------------------------------------------ backup + config + reapply task
if (-not $DryRun -and -not $Reapply) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $json  = $script:Backup | ConvertTo-Json -Depth 4
    foreach ($dir in (Join-Path $PSScriptRoot 'backups'), (Join-Path $InstallDir 'backups')) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Set-Content -Path (Join-Path $dir "backup-$stamp.json") -Value $json -Encoding UTF8
    }
    Log "Backup saved: backups\backup-$stamp.json"

    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Set-Content -Path $savedCfgPath -Value ($cfg | ConvertTo-Json -Depth 4) -Encoding UTF8

    if ($cfg.InstallReapplyTask) {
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
