#!/bin/zsh
# Analyze updates script for jamf-autoupdate-manager
# Analyzes logs and generates reports for update status

# Enable debugging
#set -x

# Basic variables
MONITOR_DIR="/var/log/jamf-autoupdate-manager"
REPORT_FILE="${MONITOR_DIR}/update_analysis.txt"
DATE=$(date +"%Y-%m-%d")

# Create monitor directory if it doesn't exist
mkdir -p "$MONITOR_DIR"
chmod 755 "$MONITOR_DIR"

# Start report
echo "Jamf Auto-Update Manager — Analysis Report - $DATE" > "$REPORT_FILE"
echo "=======================================" >> "$REPORT_FILE"

# List all managed applications
echo "\nManaged Applications:" >> "$REPORT_FILE"
ls -1 /usr/local/Installomator/app_update_*.sh | while read script; do
    app_name=$(basename "$script" | sed 's/app_update_\(.*\)\.sh/\1/')
    echo "- $app_name" >> "$REPORT_FILE"
done

# Analyze LaunchDaemons
echo "\nLaunchDaemon Status:" >> "$REPORT_FILE"
ls -1 /Library/LaunchDaemons/com.jasonaflory.jamfautoupdatemanager.*.update.plist | while read plist; do
    app_name=$(basename "$plist" | sed 's/com\.jasonaflory\.jamfautoupdatemanager\.\(.*\)\.update\.plist/\1/')
    if launchctl list | grep -q "com.jasonaflory.jamfautoupdatemanager.${app_name}.update"; then
        status="Running"
    else
        status="Not Running"
    fi
    echo "$app_name: $status" >> "$REPORT_FILE"
done

# Check update logs
echo "\nRecent Updates:" >> "$REPORT_FILE"
find "$MONITOR_DIR" -name "*_update.log" -mtime -7 | while read log; do
    app_name=$(basename "$log" | sed 's/_update\.log//')
    last_update=$(tail -n 100 "$log" | grep "Successfully updated" | tail -n 1)
    if [ -n "$last_update" ]; then
        echo "$app_name: $last_update" >> "$REPORT_FILE"
    else
        echo "$app_name: No recent successful updates" >> "$REPORT_FILE"
    fi
done

# Check for errors
echo "\nRecent Errors:" >> "$REPORT_FILE"
find "$MONITOR_DIR" -name "*_update.log" -mtime -7 | while read log; do
    app_name=$(basename "$log" | sed 's/_update\.log//')
    errors=$(tail -n 100 "$log" | grep -i "error\|failed" | tail -n 3)
    if [ -n "$errors" ]; then
        echo "$app_name:" >> "$REPORT_FILE"
        echo "$errors" >> "$REPORT_FILE"
    fi
done

# Generate summary
echo "\nSummary:" >> "$REPORT_FILE"
total_apps=$(ls -1 /usr/local/Installomator/app_update_*.sh 2>/dev/null | wc -l)
running_daemons=$(launchctl list | grep -c "com.jasonaflory.jamfautoupdatemanager.*update")
echo "Total managed applications: $total_apps" >> "$REPORT_FILE"
echo "Currently running LaunchDaemons: $running_daemons" >> "$REPORT_FILE"

# Display report
cat "$REPORT_FILE"

set +x 