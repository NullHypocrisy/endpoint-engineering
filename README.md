# Endpoint Engineering

A working toolkit of endpoint engineering scripts and tools used in day-to-day endpoint management: Intune Proactive Remediations (detection/remediation pairs) and standalone admin tools. Public so the scripts can be reused anywhere. More content types are planned.

## Structure

- `scripts/powershell/intune-remediations/` — Intune Proactive Remediation detection/remediation pairs (Dell Command Update, disk cleanup, .NET cleanup, app removal).
- `scripts/powershell/tools/` — Standalone admin tools (Microsoft Graph queries, bulk device management, .NET runtime install).

## Usage

- Remediation pairs are designed as Intune Proactive Remediations: the detection script exits 0 when compliant and 1 when remediation should run; the remediation script runs on non-compliance.
- Tools are standalone scripts. The Microsoft Graph scripts (`Get app assignment`, `Get all assigned Intune policies and apps from Group`, `Add devices to Azure Group`) require the Microsoft Graph PowerShell SDK and the scopes noted in each script. The Dell Command Update scripts require Dell Command Update (`dcu-cli.exe`) on the device.
- Scripts with configurable values (log paths, group names, group IDs) have them marked at the top of the file — set them for your environment before use.

## License

MIT — see [LICENSE](LICENSE).
