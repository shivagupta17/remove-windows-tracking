# Read-only audit of Microsoft telemetry / tracking settings. Makes NO changes.
$ErrorActionPreference = 'SilentlyContinue'
$results = New-Object System.Collections.Generic.List[object]

function Add-Result($Category, $Item, $Value, $Tracking) {
    $results.Add([pscustomobject]@{ Category = $Category; Item = $Item; Value = "$Value"; Status = $(if ($Tracking -eq $true) { 'TRACKING' } elseif ($Tracking -eq $false) { 'OK' } else { 'INFO' }) })
}
function Get-Reg($Path, $Name) {
    $p = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $p) { return $p.$Name } else { return $null }
}

# ---------- Services ----------
$svcs = @{
    'DiagTrack'        = 'Connected User Experiences and Telemetry'
    'dmwappushservice' = 'WAP Push Message Routing (telemetry routing)'
    'diagsvc'          = 'Diagnostic Execution Service'
    'WerSvc'           = 'Windows Error Reporting'
    'PcaSvc'           = 'Program Compatibility Assistant'
    'DPS'              = 'Diagnostic Policy Service'
    'lfsvc'            = 'Geolocation Service'
    'MapsBroker'       = 'Downloaded Maps Manager'
    'RetailDemo'       = 'Retail Demo Service'
    'WdiServiceHost'   = 'Diagnostic Service Host'
    'WdiSystemHost'    = 'Diagnostic System Host'
    'CDPUserSvc'       = 'Connected Devices Platform User Service'
    'CDPSvc'           = 'Connected Devices Platform Service'
    'OneSyncSvc'       = 'Sync Host (settings/account sync)'
    'InventorySvc'     = 'Inventory and Compatibility Appraisal'
}
foreach ($k in $svcs.Keys) {
    $s = Get-Service -Name "$k*" | Select-Object -First 1
    $start = Get-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\$k" 'Start'
    $startTxt = switch ($start) { 0 {'Boot'} 1 {'System'} 2 {'Automatic'} 3 {'Manual'} 4 {'Disabled'} default {'N/A'} }
    $exists = Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\$k"
    if ($s)          { Add-Result 'Service' "$k ($($svcs[$k]))" "$($s.Status) / $startTxt" ($start -ne 4) }
    elseif ($exists) { Add-Result 'Service' "$k ($($svcs[$k]))" "Status unknown / $startTxt" ($start -ne 4) }
    else             { Add-Result 'Service' "$k ($($svcs[$k]))" 'Not present' $false }
}

# ---------- Diagnostic data / telemetry ----------
$polTel = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry'
$sysTel = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry'
$eff = if ($null -ne $polTel) { $polTel } elseif ($null -ne $sysTel) { $sysTel } else { 'not set (default = Optional/Full)' }
$lvl = switch ("$eff") { '0' {'0 Security (Enterprise only)'} '1' {'1 Required/Basic'} '2' {'2 Enhanced'} '3' {'3 Optional/Full'} default {"$eff"} }
Add-Result 'Telemetry' 'Diagnostic data level (AllowTelemetry)' $lvl ("$eff" -ne '0' -and "$eff" -ne '1')
Add-Result 'Telemetry' 'Diagnostic data level >0 still sends Required data' $lvl ("$eff" -ne '0')
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications'
Add-Result 'Telemetry' 'Feedback notifications disabled (policy)' $v ($v -ne 1)
$v = Get-Reg 'HKCU:\SOFTWARE\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod'
Add-Result 'Telemetry' 'Feedback frequency (NumberOfSIUFInPeriod)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled'
Add-Result 'Telemetry' 'Tailored experiences using diagnostic data' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'LimitDiagnosticLogCollection'
Add-Result 'Telemetry' 'Limit diagnostic log collection (policy)' $v ($v -ne 1)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DisableOneSettingsDownloads'
Add-Result 'Telemetry' 'OneSettings downloads disabled (policy)' $v ($v -ne 1)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' 'AITEnable'
Add-Result 'Telemetry' 'Application Impact Telemetry disabled (AITEnable=0)' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' 'DisableInventory'
Add-Result 'Telemetry' 'Inventory Collector disabled' $v ($v -ne 1)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows' 'CEIPEnable'
Add-Result 'Telemetry' 'Customer Experience Improvement Program (CEIPEnable)' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'Disabled'
Add-Result 'Telemetry' 'Windows Error Reporting disabled' "user=$v policy=$v2" (($v -ne 1) -and ($v2 -ne 1))
$v = Get-Reg 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled'
Add-Result 'Telemetry' 'Inking & typing improvement data' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection'
Add-Result 'Telemetry' 'Restrict implicit text/ink collection (personal dictionary)' $v ($v -ne 1)

# ---------- Advertising / personalization ----------
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled'
Add-Result 'Advertising' 'Advertising ID' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' 'DisabledByGroupPolicy'
Add-Result 'Advertising' 'Advertising ID disabled by policy' $v ($v -ne 1)
$v = Get-Reg 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut'
Add-Result 'Advertising' 'Websites access language list (opt-out=1)' $v ($v -ne 1)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_TrackProgs'
Add-Result 'Advertising' 'Track app launches (Start_TrackProgs)' $v ($v -ne 0)
$cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
foreach ($n in 'SilentInstalledAppsEnabled','SystemPaneSuggestionsEnabled','SubscribedContent-338388Enabled','SubscribedContent-338389Enabled','SubscribedContent-338393Enabled','SubscribedContent-353694Enabled','SubscribedContent-353696Enabled','SoftLandingEnabled','RotatingLockScreenOverlayEnabled','PreInstalledAppsEnabled','OemPreInstalledAppsEnabled') {
    $v = Get-Reg $cdm $n
    Add-Result 'Advertising' "Suggestions/ads: $n" $v ($v -ne 0)
}
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowSyncProviderNotifications'
Add-Result 'Advertising' 'File Explorer sync provider ads' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures'
Add-Result 'Advertising' 'Consumer features (auto app installs) disabled (policy)' $v ($v -ne 1)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled'
Add-Result 'Advertising' '"Finish setting up your device" nags' $v ($v -ne 0)

# ---------- Activity / history ----------
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities'
Add-Result 'Activity' 'Activity History publishing (policy)' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities'
Add-Result 'Activity' 'Activity History upload (policy)' $v ($v -ne 0)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed'
Add-Result 'Activity' 'Activity Feed (policy)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDeviceSearchHistoryEnabled'
Add-Result 'Activity' 'Search history on this device' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsMSACloudSearchEnabled'
Add-Result 'Activity' 'Cloud content search (Microsoft account)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsAADCloudSearchEnabled'
Add-Result 'Activity' 'Cloud content search (Work/School)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled'
$v2 = Get-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions'
Add-Result 'Activity' 'Bing web search in Start menu' "BingSearchEnabled=$v DisableSearchBoxSuggestions=$v2" (($v -ne 0) -and ($v2 -ne 1))
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowCortana'
Add-Result 'Activity' 'Cortana allowed (policy)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoRecentDocsHistory'
Add-Result 'Activity' 'Recent docs history disabled' $v $null

# ---------- Copilot / Recall / AI ----------
$v = Get-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'
Add-Result 'AI' 'Windows Copilot turned off (policy)' "user=$v machine=$v2" (($v -ne 1) -and ($v2 -ne 1))
$copilotPkg = Get-AppxPackage -Name '*Copilot*'
Add-Result 'AI' 'Copilot app installed' (($copilotPkg | ForEach-Object Name) -join ', ') ([bool]$copilotPkg)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis'
$v2 = Get-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis'
Add-Result 'AI' 'Recall snapshots disabled (DisableAIDataAnalysis)' "machine=$v user=$v2" (($v -ne 1) -and ($v2 -ne 1))
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'AllowRecallEnablement'
Add-Result 'AI' 'Recall feature allowed (AllowRecallEnablement)' $v ($v -ne 0)
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\Shell\ClickToDo' 'DisableClickToDo'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo'
$v3 = Get-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo'
Add-Result 'AI' 'Click to Do disabled' "user=$v policy=$v2/$v3" (($v -ne 1) -and ($v2 -ne 1) -and ($v3 -ne 1))

# ---------- Location / sensors / app permissions ----------
$cs = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
$csm = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
foreach ($c in 'location','webcam','microphone','userAccountInformation','contacts','appointments','phoneCall','phoneCallHistory','email','userDataTasks','chat','radios','userNotificationListener','documentsLibrary','picturesLibrary','videosLibrary','broadFileSystemAccess','appDiagnostics','activity','bluetoothSync','graphicsCaptureProgrammatic','cellularData') {
    $u = Get-Reg "$cs\$c" 'Value'; $m = Get-Reg "$csm\$c" 'Value'
    if ($null -ne $u -or $null -ne $m) {
        $effective = if ($m -eq 'Deny') { 'Deny' } elseif ($null -ne $u) { $u } else { $m }
        $track = if ($c -in 'location','userAccountInformation','appDiagnostics','activity','contacts','appointments','email','phoneCallHistory','userNotificationListener') { $effective -eq 'Allow' } else { $null }
        Add-Result 'Permissions' "App access: $c" "machine=$m user=$u" $track
    }
}
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' 'DisableLocation'
Add-Result 'Permissions' 'Location disabled (policy)' $v $null
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice' 'AllowFindMyDevice'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Settings\FindMyDevice' 'LocationSyncEnabled'
Add-Result 'Permissions' 'Find My Device location sync' "policy=$v sync=$v2" (($v -ne 0) -and ($v2 -ne 0))
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled'
Add-Result 'Permissions' 'Background apps globally disabled' $v $null

# ---------- Sync / cloud ----------
$v = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync' 'SyncPolicy'
Add-Result 'Cloud' 'Settings sync (SyncPolicy 5 = off)' $v ($v -ne 5)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'AllowClipboardHistory'
$v2 = Get-Reg 'HKCU:\Software\Microsoft\Clipboard' 'EnableCloudClipboard'
Add-Result 'Cloud' 'Cloud clipboard sync' "policy=$v user=$v2" ($v2 -eq 1)
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC'
$od = Get-Process OneDrive
Add-Result 'Cloud' 'OneDrive running' $(if ($od) {'Running'} else {'Not running'}) $null
$v = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode'
Add-Result 'Cloud' 'Delivery Optimization P2P (3=Internet peers)' "config=$v policy=$v2" (($v -eq 3) -or ($v2 -eq 3))
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen'
Add-Result 'Cloud' 'SmartScreen (sends URLs/files to MS - security feature)' $v $null
$v = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SpynetReporting'
$v2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent'
Add-Result 'Cloud' 'Defender cloud protection / sample submission (security feature)' "MAPS=$v Samples=$v2" $null

# ---------- Microsoft Edge ----------
$ep = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
foreach ($n in 'DiagnosticData','PersonalizationReportingEnabled','UserFeedbackAllowed','EdgeShoppingAssistantEnabled','ShowRecommendationsEnabled','SpotlightExperiencesAndRecommendationsEnabled','EdgeCollectionsEnabled','HubsSidebarEnabled','ConfigureDoNotTrack','StartupBoostEnabled','BackgroundModeEnabled') {
    $v = Get-Reg $ep $n
    $track = switch ($n) { 'DiagnosticData' { $v -ne 0 } 'ConfigureDoNotTrack' { $v -ne 1 } default { $v -ne 0 } }
    Add-Result 'Edge' "Edge policy: $n" $v $track
}

# ---------- Office ----------
$v = Get-Reg 'HKCU:\Software\Policies\Microsoft\office\common\clienttelemetry' 'SendTelemetry'
Add-Result 'Office' 'Office client telemetry (3 = off)' $v $(if (Test-Path 'HKCU:\Software\Microsoft\Office') { $v -ne 3 } else { $null })
$v = Get-Reg 'HKCU:\Software\Policies\Microsoft\office\16.0\common\privacy' 'controllerconnectedservicesenabled'
Add-Result 'Office' 'Office optional connected experiences (2 = off)' $v $(if (Test-Path 'HKCU:\Software\Microsoft\Office') { $v -ne 2 } else { $null })

# ---------- Scheduled tasks ----------
$taskPaths = @(
    '\Microsoft\Windows\Application Experience\',
    '\Microsoft\Windows\Customer Experience Improvement Program\',
    '\Microsoft\Windows\Autochk\',
    '\Microsoft\Windows\DiskDiagnostic\',
    '\Microsoft\Windows\Feedback\Siuf\',
    '\Microsoft\Windows\Windows Error Reporting\',
    '\Microsoft\Windows\Maps\',
    '\Microsoft\Windows\CloudExperienceHost\',
    '\Microsoft\Windows\Flighting\',
    '\Microsoft\Windows\Device Information\',
    '\Microsoft\Windows\PI\',
    '\Microsoft\Windows\NetTrace\',
    '\Microsoft\Office\'
)
foreach ($tp in $taskPaths) {
    foreach ($t in (Get-ScheduledTask -TaskPath $tp)) {
        Add-Result 'Scheduled Task' "$($t.TaskPath)$($t.TaskName)" $t.State ($t.State -ne 'Disabled')
    }
}
foreach ($t in (Get-ScheduledTask | Where-Object { $_.TaskName -match 'Telemetry|Consolidator|Compatibility Appraiser|ProgramDataUpdater|UsbCeip|Proxy|QueueReporting|Sqm|MareBackup|StartupAppTask|PcaPatchDbTask|CEIP|FeedbackHub' })) {
    $key = "$($t.TaskPath)$($t.TaskName)"
    if (-not ($results | Where-Object { $_.Item -eq $key })) { Add-Result 'Scheduled Task' $key $t.State ($t.State -ne 'Disabled') }
}

# ---------- Autologgers (ETW) ----------
foreach ($al in 'AutoLogger-Diagtrack-Listener','Diagtrack-Listener','SQMLogger') {
    $v = Get-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$al" 'Start'
    if ($null -ne $v) { Add-Result 'ETW Autologger' $al "Start=$v" ($v -ne 0) }
}

# ---------- Hosts file blocking ----------
$hosts = Get-Content "$env:SystemRoot\System32\drivers\etc\hosts"
$blocked = ($hosts | Where-Object { $_ -match '^\s*(0\.0\.0\.0|127\.0\.0\.1)\s+.*(vortex|telemetry|watson|settings-win)' }).Count
Add-Result 'Network' 'Telemetry hosts blocked in hosts file' $blocked ($blocked -eq 0)

# ---------- Output ----------
$results | Export-Csv -NoTypeInformation -Path (Join-Path $PSScriptRoot 'audit-results.csv') -Encoding UTF8
$results | Sort-Object Category, Status | Format-Table -AutoSize -Wrap | Out-String -Width 220
"`nSUMMARY: {0} TRACKING, {1} OK, {2} INFO" -f ($results | Where-Object Status -eq 'TRACKING').Count, ($results | Where-Object Status -eq 'OK').Count, ($results | Where-Object Status -eq 'INFO').Count
