<#
.SYNOPSIS
  Undoes apply-privacy.ps1 using a backup file. Run as Administrator.
.PARAMETER BackupFile
  Backup to restore. Defaults to the OLDEST backup (= your original settings).
#>
[CmdletBinding()]
param([string]$BackupFile)

$ErrorActionPreference = 'Stop'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Error 'Run this script as Administrator.'; exit 1 }

if (-not $BackupFile) {
    $dirs = @((Join-Path $PSScriptRoot 'backups'), (Join-Path $env:ProgramData 'PrivacyHardening\backups'))
    $BackupFile = Get-ChildItem -Path $dirs -Filter 'backup-*.json' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $BackupFile -or -not (Test-Path $BackupFile)) { Write-Error 'No backup file found.'; exit 1 }
Write-Host "Restoring from $BackupFile"

# Stop the re-apply task first so it doesn't undo the restore at next logon
Unregister-ScheduledTask -TaskName 'PrivacyHardening-Reapply' -Confirm:$false -ErrorAction SilentlyContinue

$failed = 0
foreach ($e in (Get-Content -Raw $BackupFile | ConvertFrom-Json)) {
    try {
        switch ($e.Type) {
            'Reg' {
                if ($e.Existed) {
                    if (-not (Test-Path -LiteralPath $e.Path)) { New-Item -Path $e.Path -Force | Out-Null }
                    New-ItemProperty -LiteralPath $e.Path -Name $e.Name -Value $e.Data -PropertyType $e.Kind -Force | Out-Null
                } elseif (Test-Path -LiteralPath $e.Path) {
                    Remove-ItemProperty -LiteralPath $e.Path -Name $e.Name -ErrorAction SilentlyContinue
                }
            }
            'Service' {
                Set-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($e.Name)" -Name Start -Value ([int]$e.Start)
                if ([int]$e.Start -eq 2) { Start-Service -Name $e.Name -ErrorAction SilentlyContinue }
            }
            'Task' {
                if ($e.Enabled) { Enable-ScheduledTask -TaskPath $e.Path -TaskName $e.Name -ErrorAction Stop | Out-Null }
            }
        }
    } catch {
        $failed++
        Write-Warning "Could not restore $($e.Type) $($e.Path)$($e.Name): $($_.Exception.Message)"
    }
}
Write-Host "Restore finished ($failed failures). Restart the PC to complete." -ForegroundColor Yellow
