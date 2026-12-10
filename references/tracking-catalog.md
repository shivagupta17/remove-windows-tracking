# Windows Tracking Catalog & Impact Reference

Use this reference when explaining each category to the user.

## Restart & Update Persistence
- **Disable** (`Start=4` for services, `Disabled` for tasks, registry policies)
  **survives restarts**.
- Major **Windows feature updates** (and occasional monthly updates) can reset
  services like `DiagTrack`. Installing the `PrivacyHardening-Reapply` logon
  scheduled task automatically re-applies choices at logon.

## 1. Services
| Service | Purpose | Impact if Disabled |
|---|---|---|
| `DiagTrack` | Main Connected User Experiences & Telemetry upload service | Diagnostic Data Viewer stops; no normal impact |
| `dmwappushservice` | MDM/WAP push routing; assists DiagTrack | None on home PCs (only needed for Intune/MDM) |
| `WerSvc` | Windows Error Reporting | Crash reports not sent; no "check for solutions" |
| `InventorySvc` | App/driver/hardware inventory for compatibility | Less precise pre-upgrade readiness checks |
| `PcaSvc` | Program Compatibility Assistant | No "installed correctly?" popups (manual compat still works) |
| `RetailDemo` | Store display demo mode | None |
| `MapsBroker` | Offline map downloads/updates | Offline maps don't auto-update (online maps work) |
| `diagsvc` | Support troubleshooter diagnostic execution | Built-in support diagnostics may not run |
| `lfsvc` | Geolocation Service | **Breaks auto time zone, Weather, Maps, Find My Device** |
| `CDPSvc` / `CDPUserSvc` | Connected Devices Platform | **Breaks Phone Link, Nearby Share, Continue on PC** |
| `OneSyncSvc` | Account/Mail/Calendar sync host | **Breaks built-in Mail & Calendar sync** |
| `DPS` / `WdiServiceHost` / `WdiSystemHost` | Diagnostic Policy & local problem detection | **Not recommended:** breaks network troubleshooters |

## 2. Scheduled Tasks
- **Safe to disable:** `Microsoft Compatibility Appraiser`, `MareBackup`,
  `PcaPatchDbTask`, `StartupAppTask`, `Consolidator`, `UsbCeip`,
  `Autochk\Proxy`, `Device Information\Device` & `Device User`,
  `Feedback\Siuf\DmClient*`, `QueueReporting`, `SustainabilityTelemetry`,
  `MapsToastTask`.
- **Keep:** `SdbinstMergeDbTask` (legacy app compatibility shims),
  `CloudExperienceHost\CreateObjectTask` (account/Windows Hello setup UI).

## 3. Telemetry Policies & Windows Editions
- **Windows Home** floors `AllowTelemetry` at `1` (Required) even if set to `0`.
  Disabling `DiagTrack` stops actual uploads.
- Setting policy keys causes Windows Settings to display *"Some settings are
  managed by your organization"*—this is normal and reversible.
- `AutoLogger-Diagtrack-Listener` and `SQMLogger` ETW autologgers require
  Administrator rights to read/modify.

## 4. Ads, Suggestions & Widgets
- `ContentDeliveryManager` keys stop Start/Settings suggestions, tips,
  silent promoted app installs, and lock screen Spotlight overlays.
- **Widgets (`AllowNewsAndInterests`):** On Windows 11 23H2/24H2+, the
  User Choice Protection Driver (`UCPD`) blocks modifying `Dsh\AllowNewsAndInterests`
  even as Administrator. Users can disable Widgets via **Settings →
  Personalization → Taskbar → Widgets**.

## 5. Activity, Search & AI
- Disabling Bing web search in Start (`BingSearchEnabled=0`,
  `DisableSearchBoxSuggestions=1`) keeps Start search fast and local-only.
- Blocking Copilot, Recall (`DisableAIDataAnalysis=1`,
  `AllowRecallEnablement=0`), and Click to Do (`DisableClickToDo=1`) does not
  affect browser access to AI websites.

## 6. App Permissions & Sync
- Denying `appDiagnostics`, `userAccountInformation`, and `activity` has little
  to no impact on desktop apps.
- Warn laptop users before denying `location` or `FindMyDevice` (`LocationSyncEnabled`).

## 7. Edge, Office & Hosts File
- Edge policies trigger *"Your browser is managed by your organization"* in Edge.
- Office `controllerconnectedservicesenabled=2` disables *optional* connected
  experiences while keeping sign-in, OneDrive save, and spell-check working.
- **Hosts file blocking** is generally not recommended when `DiagTrack` is
  disabled, as Windows Defender flags or reverts Microsoft telemetry host blocks.
