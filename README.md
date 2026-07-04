# jamf-autoupdate-manager

Automated application patch layer for Jamf Pro fleets. Uses [Installomator](https://github.com/Installomator/Installomator) for updates, LaunchDaemons for scheduling, and structured logging for monitoring and Jamf inventory reporting.

**Status:** Personal project — never used in production. Published as portfolio / reference implementation.

**Author:** Jason Flory

## Overview

jamf-autoupdate-manager maintains up-to-date third-party applications on managed Macs. It downloads and configures Installomator, creates per-application update scripts, schedules updates via LaunchDaemons, and provides monitoring, logging, and analysis tooling integrated with Jamf Pro policies.

## Components

| Script | Role |
|--------|------|
| `setup.sh` | Initial setup — Installomator, per-app update scripts, LaunchDaemons, monitor/analyze helpers |
| `monitor.sh` | Tracks active update processes, resource usage, and system stats |
| `analyze.sh` | Generates update status reports from logs and LaunchDaemon state |

## Directory layout (on managed Mac)

```plaintext
/usr/local/Installomator/
├── Installomator.sh
├── app_update_[appname].sh
├── analyze_updates.sh      # deployed by setup.sh
└── monitor_updates.sh      # deployed by setup.sh

/var/log/jamf-autoupdate-manager/
├── [appname]_update.log
├── monitor.log
├── update_analysis.txt
├── system_stats.log
└── jamf_status.plist

/Library/LaunchDaemons/
├── com.jasonaflory.jamfautoupdatemanager.monitor.plist
└── com.jasonaflory.jamfautoupdatemanager.[appname].plist
```

## Jamf Pro policy parameters

```bash
# Parameter 4: Application name (Installomator label, e.g. firefoxpkg)
# Parameter 5: Notification mode (silent / notify)
# Parameter 6: Debug level (0 / 1)
```

CLI usage:

```bash
sudo ./setup.sh microsoftedge silent 0
```

## Update cycle

1. LaunchDaemon fires on interval (default: every 5 minutes for app daemons).
2. Checks whether the application is running — defers if so.
3. Verifies last update time via `jamf_status.plist` — skips if already updated today.
4. Runs Installomator for the app label.
5. Logs results; updates status plist for Jamf Extension Attribute reporting.

## Monitoring

- Monitor LaunchDaemon runs hourly (with random delay to stagger fleet load).
- Tracks CPU/memory/disk, active update processes, LaunchDaemon status, network/VPN.
- Log rotation keeps `system_stats.log` bounded.

## Status types (Jamf reporting)

- **Active** — system running normally
- **Failed** — update attempt unsuccessful
- **Complete** — update finished successfully

## Troubleshooting

```bash
# Status plist
defaults read /var/log/jamf-autoupdate-manager/jamf_status.plist

# LaunchDaemons
launchctl list | grep com.jasonaflory.jamfautoupdatemanager

# Per-app log
tail -f /var/log/jamf-autoupdate-manager/firefoxpkg_update.log

# Analysis report
sudo /usr/local/Installomator/analyze_updates.sh
# or standalone: sudo ./analyze.sh
```

## Requirements

- macOS with Jamf Pro (or manual root execution for testing)
- Network access to Installomator GitHub raw URL and apple.com (reachability check)
- Installomator-compatible app labels

## License

MIT — see [LICENSE](LICENSE).
