---
name: remove-windows-tracking
description: >-
  Audits and disables Microsoft telemetry, tracking services, scheduled tasks,
  ads, and AI data collection on Windows 10/11 through an interactive,
  reversible workflow. Use this skill when the user asks to check, audit,
  reduce, or remove Windows tracking, telemetry, or privacy-invasive defaults.
---

# Remove Windows Tracking

Audit a Windows 10/11 PC for Microsoft telemetry and data collection, walk the
user through each category with clear impact explanations, and apply only the
changes they approve—with automatic backups and a one-click restore script.

## Workflow

### 1. Run a Read-Only Audit
1. Check OS edition (`HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion`) and
   whether Edge/Office are installed.
   - Note: Windows **Home** cannot set `AllowTelemetry=0` (it floors at `1`
     Required); disabling `DiagTrack` is what stops uploads.
2. Run [audit-tracking.ps1](./scripts/audit-tracking.ps1) (outside any sandbox
   that blocks `Get-Service` or `Get-ScheduledTask`).
3. Summarize the results grouped into:
   - **Active tracking** (services, scheduled tasks, telemetry policies, ads,
     activity/search/AI, app permissions, Edge/Office, hosts).
   - **Already private**.
   - **Security features left untouched** (Windows Defender cloud protection,
     SmartScreen).
4. Offer to walk through the items category by category before changing anything.

### 2. Interactive Category-by-Category Decisions
Walk through the 7 categories one at a time using
[tracking-catalog.md](./references/tracking-catalog.md) to explain what each
item does, what breaks if disabled, and whether it survives restarts/updates:

1. **Telemetry Services** (plus whether to install a logon task to re-apply
   settings if Windows updates reset them).
2. **Telemetry Scheduled Tasks**.
3. **Telemetry Policies & ETW Autologgers**.
4. **Ads, Suggestions & Widgets**.
5. **Activity History, Search & AI** (Bing in Start, Cortana, Copilot, Recall,
   Click to Do).
6. **App Permissions & Cloud Sync** (warn laptop users before disabling Location
   or Find My Device).
7. **Edge, Office & Hosts File** (warn that Edge will display *"Your browser is
   managed by your organization"* when policies are set).

Record all approved choices in `decisions.md` before writing or modifying the
apply script.

### 3. Dry Run & Apply
1. Customize [apply-privacy.ps1](./scripts/apply-privacy.ps1) so it only applies
   the user's approved choices, creates a System Restore point, saves a JSON
   backup (`backups/backup-<timestamp>.json`), and optionally installs the
   `PrivacyHardening-Reapply` logon task.
2. Run a dry run first (no admin rights needed):
   `powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/apply-privacy.ps1 -DryRun`
3. Present the dry-run summary and ask for confirmation.
4. Run elevated as Administrator. If the agent shell cannot trigger a UAC prompt,
   instruct the user to double-click [Apply-Privacy.cmd](./scripts/Apply-Privacy.cmd)
   and restart their PC.

### 4. Verify After Restart
1. Check `%ProgramData%\PrivacyHardening\last-run.log`, the backup file in
   `backups/`, and the `PrivacyHardening-Reapply` scheduled task state.
2. Re-run [audit-tracking.ps1](./scripts/audit-tracking.ps1) and confirm that
   only the items the user chose to keep remain active.
3. If `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests` fails with
   *Unauthorized operation*, explain that Windows 11's `UCPD` driver protects
   that key and tell the user to toggle Widgets off in **Settings →
   Personalization → Taskbar → Widgets**.
4. Remind the user they can undo all changes anytime by running
   [Restore-Privacy.cmd](./scripts/Restore-Privacy.cmd) (or
   [restore-privacy.ps1](./scripts/restore-privacy.ps1) as Administrator).
