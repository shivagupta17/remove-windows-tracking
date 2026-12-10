# Remove Windows Tracking (Antigravity Skill + Scripts)

An interactive, reversible **Antigravity Skill** and PowerShell toolkit to audit and disable Microsoft telemetry, tracking services, scheduled tasks, ads, and AI data collection on Windows 10 and Windows 11.

## Features
- **Read-only audit first** (`scripts/audit-tracking.ps1`) — inspects services, scheduled tasks, telemetry policies, ads, AI features (Copilot/Recall/Click to Do), app permissions, Edge, and Office without changing anything.
- **Interactive decision workflow** — explains what each setting does and what breaks if you disable it, so you stay in control (e.g., keeping Phone Link, Location/Find My Device, or Windows Defender/SmartScreen).
- **Safe & reversible** — creates a System Restore point, backs up every original value to `backups/backup-<timestamp>.json`, and includes `Restore-Privacy.cmd` to undo everything cleanly.
- **Update-resistant** — optionally installs a `PrivacyHardening-Reapply` scheduled task to re-apply your choices if a Windows update resets them.

## Option 1: Use as an Antigravity Skill

Clone this repository into your global Antigravity skills folder:

```powershell
git clone https://github.com/shivagupta17/remove-windows-tracking.git "$env:USERPROFILE\.gemini\config\skills\remove-windows-tracking"
```

Or into a project's `.agents/skills/remove-windows-tracking` folder. Then ask your agent:
> *"Check if Microsoft is tracking me on this Windows machine and help me remove it."*

## Option 2: Run Manually (Without an Agent)

1. **Audit your PC (read-only):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\audit-tracking.ps1
   ```
2. **Preview changes (dry run, no admin needed):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\apply-privacy.ps1 -DryRun
   ```
3. **Apply changes:** Double-click `scripts\Apply-Privacy.cmd` (accept the UAC prompt), then restart your PC.
4. **Undo everything:** Double-click `scripts\Restore-Privacy.cmd` (accept the UAC prompt), then restart your PC.

## What Is Left Alone
- **Windows Defender** cloud protection and **SmartScreen** (security features).
- Compatibility shims (`SdbinstMergeDbTask`) and Windows Hello/account setup (`CloudExperienceHost`).
