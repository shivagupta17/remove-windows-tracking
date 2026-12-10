# Remove Windows Tracking (Universal AI Skill + Interactive Scripts)

An interactive, reversible **Agent Skill** (`SKILL.md`) and PowerShell toolkit to audit and disable Microsoft telemetry, tracking services, scheduled tasks, ads, and AI data collection on Windows 10 and Windows 11.

Works with **any AI coding tool** that supports `SKILL.md` (**Claude Code, OpenAI Codex, Antigravity, Gemini CLI, Cursor**, etc.) — or **standalone without an AI agent** via an interactive terminal wizard.

## Features
- **Read-only audit first** (`scripts/audit-tracking.ps1`) — inspects services, scheduled tasks, telemetry policies, ads, AI features (Copilot/Recall/Click to Do), app permissions, Edge, and Office without changing anything.
- **You choose what to disable** — both the AI skill and the manual script (`Apply-Privacy.cmd` / `-Interactive`) let you review each category and keep features you want (e.g., Location/Find My Device, Phone Link, Mail/Calendar sync).
- **Safe & reversible** — creates a System Restore point, backs up every original value to `backups/backup-<timestamp>.json`, and includes `Restore-Privacy.cmd` to undo everything cleanly.
- **Update-resistant** — optionally installs a `PrivacyHardening-Reapply` scheduled task that remembers your exact choices (`config.json`) and re-applies them at logon if a Windows update resets them.

---

## Option 1: Use as an AI Agent Skill

Clone this repository into your preferred AI tool's skills directory:

| Tool | Global Skill Path (PowerShell) |
|---|---|
| **Claude Code** | `git clone https://github.com/shivagupta17/remove-windows-tracking.git "$env:USERPROFILE\.claude\skills\remove-windows-tracking"` |
| **OpenAI Codex** | `git clone https://github.com/shivagupta17/remove-windows-tracking.git "$env:USERPROFILE\.codex\skills\remove-windows-tracking"` |
| **Antigravity** | `git clone https://github.com/shivagupta17/remove-windows-tracking.git "$env:USERPROFILE\.gemini\config\skills\remove-windows-tracking"` |
| **Gemini CLI** | `git clone https://github.com/shivagupta17/remove-windows-tracking.git "$env:USERPROFILE\.gemini\skills\remove-windows-tracking"` |
| **Project / Universal** | `git clone https://github.com/shivagupta17/remove-windows-tracking.git ".agents\skills\remove-windows-tracking"` |

Then ask your AI assistant:
> *"Check if Microsoft is tracking me on this Windows machine and help me remove it."*

---

## Option 2: Run Manually (Interactive Wizard, No AI Needed)

1. **Clone or download** this repository.
2. **Audit your PC (read-only):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\audit-tracking.ps1
   ```
3. **Preview interactively (dry run, no admin needed):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\apply-privacy.ps1 -Interactive -DryRun
   ```
4. **Choose & apply interactively:**
   Double-click **`scripts\Apply-Privacy.cmd`** (and click **Yes** on the UAC prompt).
   For each of the 7 categories, you can choose:
   - `[R]` **Recommended** (press Enter)
   - `[C]` **Customize each item** one by one
   - `[S]` **Skip** the category
5. **Restart your PC** for all changes to take effect.
6. **Undo everything anytime:**
   Double-click **`scripts\Restore-Privacy.cmd`** (accept the UAC prompt), then restart your PC.

## What Is Left Alone
- **Windows Defender** cloud protection and **SmartScreen** (security features).
- Compatibility shims (`SdbinstMergeDbTask`) and Windows Hello/account setup (`CloudExperienceHost`).
