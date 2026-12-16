# Runbook: paged on a Windows-hosted service

> **Validation status:** the commands below must be run once on a real Windows Server
> before this runbook is trusted. Fill this in after your lab run:
> `Validated on: ____ (Windows Server ____, EC2/VM) by: ____`

**Method first.** The incident method is the same as on Linux: symptoms before the OS, mitigate before root cause, escalate early if you are out of your depth. Only the tooling differs.

## 0. Before touching the host (minutes 0-3)
- Dashboard / APM: is the user-facing symptom real? Is it one node or all nodes?
- Recent changes: deploy, patching (Windows Update reboots are a classic), certificate expiry, firewall rule.
- Dependencies: database, network, upstream feed.

## 1. Connect and check the service (minutes 3-5)
```powershell
# Remote shell: RDP, or PowerShell remoting
Enter-PSSession -ComputerName <host>

Get-Service -Name <ServiceName>                     # Running? StartType?
Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name, Id, CPU, WS
Get-NetTCPConnection -State Listen | Where-Object LocalPort -eq <port>   # is it listening?
```

## 2. Resources (minutes 5-8)
The four counters that cover most cases:

```powershell
Get-Counter '\Processor(_Total)\% Processor Time',
            '\Memory\Available MBytes',
            '\PhysicalDisk(_Total)\Avg. Disk sec/Read',
            '\Network Interface(*)\Bytes Total/sec' -SampleInterval 2 -MaxSamples 3
Get-PSDrive -PSProvider FileSystem                  # disk full?
```

## 3. Logs (minutes 8-12)
```powershell
Get-WinEvent -FilterHashtable @{
  LogName   = 'Application','System'
  Level     = 1,2,3                                 # critical, error, warning
  StartTime = (Get-Date).AddMinutes(-30)
} | Select-Object -First 20 TimeCreated, Id, ProviderName, Message
```
Look for: service crash (event 7034 / 7031 in System), unhandled exception, "out of memory", disk errors, an unexpected restart (event 6005 / 6006 / 41).

## 4. Mitigate
- Service hung or leaking: capture a dump if the team needs one for root cause, then `Restart-Service <ServiceName>`.
- One bad node of several: take it out of rotation, do not debug it live under load.
- No progress after about 15 minutes: **escalate to the Windows owner** and keep incident communication going. Knowing when to hand over is part of the job.

## 5. Afterwards
- Does the Datadog Agent collect this host's logs and metrics (Windows Event Log, perf counters)? If not, the next incident starts blind: add it.
- Update this runbook with what was actually different from the Linux case.

## Linux to Windows cheat sheet
| Linux | Windows |
|---|---|
| `systemctl status X` | `Get-Service X` |
| `journalctl -u X --since "30 min ago"` | `Get-WinEvent` (see above) |
| `top` / `htop` | Task Manager / `Get-Process` / `Get-Counter` |
| `ss -tlnp` | `Get-NetTCPConnection -State Listen` |
| `df -h` | `Get-PSDrive` |
| `systemctl restart X` | `Restart-Service X` |
