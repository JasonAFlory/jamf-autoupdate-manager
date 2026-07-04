#!/bin/zsh
# jamf-autoupdate-manager setup script
# Purpose: Updates applications using Installomator and creates LaunchDaemon for automatic updates
# Author: Jason Flory    
# History: 31/01/2025
# Changes: 
# 1.0 - Initial release



# Enable debugging
set -x

# Basic variables
INSTALLOMATOR="/usr/local/Installomator/Installomator.sh"
INSTALLOMATOR_URL="https://raw.githubusercontent.com/Installomator/Installomator/main/Installomator.sh"
MONITOR_DIR="/var/log/jamf-autoupdate-manager"
SCRIPT_DIR="/usr/local/Installomator"
LOG_DIR="$MONITOR_DIR"

# Parameter handling
if [[ -n "$4" ]]; then
    # Running from Jamf
    APP_NAME="$4"
    NOTIFY="${5:-silent}"
    DEBUG_MODE="${6:-0}"
elif [[ -n "$1" ]]; then
    # Running from command line
    APP_NAME="$1"
    NOTIFY="${2:-silent}"
    DEBUG_MODE="${3:-0}"
else
    echo "Error: No application specified. Use parameter 4 (Jamf) or parameter 1 (CLI)"
    echo "Usage: $0 [app_name] [notify/silent] [debug_level]"
    echo "Example: $0 microsoftedge silent 0"
    exit 1
fi

# Set paths
LOCAL_SCRIPT="$SCRIPT_DIR/app_update_${APP_NAME}.sh"
LAUNCH_DAEMON_PATH="/Library/LaunchDaemons/com.jasonaflory.jamfautoupdatemanager.${APP_NAME}.plist"
LOG_FILE="$LOG_DIR/${APP_NAME}_update.log"

# Add status file for Jamf reporting
STATUS_FILE="$MONITOR_DIR/jamf_status.plist"

update_jamf_status() {
    # Only update status file if significant change
    local current_status=$(defaults read "$STATUS_FILE" UpdateStatus 2>/dev/null)
    if [[ "$current_status" != "$1" ]] && [[ ! -f "$STATUS_FILE" || $(find "$STATUS_FILE" -mtime +1) ]]; then
        defaults write "$STATUS_FILE" LastUpdateTime -string "$(date +%Y-%m-%d)"
        defaults write "$STATUS_FILE" LastUpdatedApp -string "$APP_NAME"
        defaults write "$STATUS_FILE" UpdateStatus -string "$1"
    fi
}

echo "Paths:"
echo "LOCAL_SCRIPT: $LOCAL_SCRIPT"
echo "LAUNCH_DAEMON: $LAUNCH_DAEMON_PATH"
echo "LOG_FILE: $LOG_FILE"

# Create required directories
for dir in "$SCRIPT_DIR" "$LOG_DIR"; do
    if [ ! -d "$dir" ]; then
        echo "Creating directory: $dir"
        mkdir -p "$dir"
        chmod 755 "$dir"
    fi
done

# Create analyze_updates.sh if it doesn't exist
ANALYZE_SCRIPT="$SCRIPT_DIR/analyze_updates.sh"
if [ ! -f "$ANALYZE_SCRIPT" ]; then
    echo "Creating analyze script..."
    cat << 'EOF' > "$ANALYZE_SCRIPT"
#!/bin/zsh
# Analyze updates script for jamf-autoupdate-manager
# Analyzes logs and generates reports for update status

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
EOF

    # Set permissions for analyze script
    chmod 755 "$ANALYZE_SCRIPT"
    chown root:wheel "$ANALYZE_SCRIPT"
    echo "Created analyze script at $ANALYZE_SCRIPT"
fi

# Create monitor_updates.sh if it doesn't exist
MONITOR_SCRIPT="$SCRIPT_DIR/monitor_updates.sh"
if [ ! -f "$MONITOR_SCRIPT" ]; then
    echo "Creating monitor script..."
    cat << 'EOF' > "$MONITOR_SCRIPT"
#!/bin/zsh
# Monitor updates script for jamf-autoupdate-manager
# Monitors update processes and logs system status

# Basic variables
MONITOR_DIR="/var/log/jamf-autoupdate-manager"
STATS_FILE="${MONITOR_DIR}/system_stats.log"
DATE=$(date +"%Y-%m-%d %H:%M:%S")

# Create monitor directory if it doesn't exist
mkdir -p "$MONITOR_DIR"
chmod 755 "$MONITOR_DIR"

# Get system stats
get_system_stats() {
    CPU_USAGE=$(top -l 1 | grep "CPU usage" | awk '{print $3}' | cut -d% -f1)
    MEM_FREE=$(memory_pressure | grep "System-wide memory free percentage" | awk '{print $5}')
    DISK_FREE=$(df -h / | awk 'NR==2 {print $4}')
    LOAD_AVG=$(sysctl -n vm.loadavg | awk '{print $2}')
    
    echo "$DATE - CPU: ${CPU_USAGE}%, Memory Free: ${MEM_FREE}%, Disk Free: ${DISK_FREE}, Load: ${LOAD_AVG}" >> "$STATS_FILE"
}

# Check running update processes
check_processes() {
    echo "\nActive Update Processes:" >> "$STATS_FILE"
    ps aux | grep -i "installomator\|app_update" | grep -v grep >> "$STATS_FILE"
}

# Check LaunchDaemon status
check_launchdaemons() {
    echo "\nLaunchDaemon Status:" >> "$STATS_FILE"
    launchctl list | grep "com.jasonaflory.jamfautoupdatemanager" >> "$STATS_FILE"
}

# Check network connectivity
check_network() {
    echo "\nNetwork Status:" >> "$STATS_FILE"
    ping -c 1 www.apple.com >/dev/null 2>&1 && echo "Internet: Connected" >> "$STATS_FILE" || echo "Internet: Disconnected" >> "$STATS_FILE"
    
    # Check VPN if applicable
    if scutil --nc list | grep -q "Connected"; then
        echo "VPN: Connected" >> "$STATS_FILE"
    else
        echo "VPN: Disconnected" >> "$STATS_FILE"
    fi
}

# Main monitoring loop
echo "\n=== Monitoring Report: $DATE ===" >> "$STATS_FILE"
get_system_stats
check_processes
check_launchdaemons
check_network

# Rotate log if too large (keep last 10000 lines)
if [ -f "$STATS_FILE" ]; then
    tail -n 10000 "$STATS_FILE" > "$STATS_FILE.tmp" && mv "$STATS_FILE.tmp" "$STATS_FILE"
fi

# Display current status
tail -n 50 "$STATS_FILE"
EOF

    # Set permissions for monitor script
    chmod 755 "$MONITOR_SCRIPT"
    chown root:wheel "$MONITOR_SCRIPT"
    echo "Created monitor script at $MONITOR_SCRIPT"

    # Create LaunchDaemon for monitor script
    MONITOR_DAEMON="/Library/LaunchDaemons/com.jasonaflory.jamfautoupdatemanager.monitor.plist"
    cat << EOF > "$MONITOR_DAEMON"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.jasonaflory.jamfautoupdatemanager.monitor</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/zsh</string>
        <string>$MONITOR_SCRIPT</string>
    </array>
    <key>StartInterval</key>
    <integer>3600</integer>
    <key>RunAtLoad</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${MONITOR_DIR}/monitor.log</string>
    <key>StandardErrorPath</key>
    <string>${MONITOR_DIR}/monitor.log</string>
</dict>
</plist>
EOF

    # Set permissions and load monitor LaunchDaemon
    chmod 644 "$MONITOR_DAEMON"
    chown root:wheel "$MONITOR_DAEMON"
    launchctl bootstrap system "$MONITOR_DAEMON"
fi

# Download/Update Installomator if needed
if [ ! -f "$INSTALLOMATOR" ]; then
    echo "Downloading Installomator..."
    curl -s "$INSTALLOMATOR_URL" -o "$INSTALLOMATOR"
    chmod 755 "$INSTALLOMATOR"
fi

# Create local update script
echo "Creating local update script..."
cat << EOF > "$LOCAL_SCRIPT"
#!/bin/zsh
# Update script for $APP_NAME
# Created: $(date +"%Y-%m-%d")
# Part of jamf-autoupdate-manager

INSTALLOMATOR="$INSTALLOMATOR"
APP_NAME="$APP_NAME"
LOG_FILE="$LOG_FILE"

# Setup logging
exec 1>> "$LOG_FILE"
exec 2>> "$LOG_FILE"

echo "Starting update check at $(date)"

# Run update if app is not running
if ! pgrep -f "$APP_NAME" >/dev/null; then
    "$INSTALLOMATOR" "$APP_NAME" NOTIFY=silent DEBUG=0
else
    echo "Application is running, update deferred"
fi
EOF

# Set script permissions
chmod 755 "$LOCAL_SCRIPT"
chown root:wheel "$LOCAL_SCRIPT"

# Create LaunchDaemon
echo "Creating LaunchDaemon for $APP_NAME..."
cat << EOF > "$LAUNCH_DAEMON_PATH"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.jasonaflory.jamfautoupdatemanager.${APP_NAME}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/zsh</string>
        <string>-c</string>
        <string>
            # Check if app is running
            if ! pgrep -f "${APP_NAME}" >/dev/null; then
                # App not running, check last update time
                LAST_UPDATE=$(defaults read "$STATUS_FILE" LastUpdateTime 2>/dev/null)
                CURRENT_DATE=$(date +%Y-%m-%d)
                
                # Only update if not already updated today
                if [[ "$LAST_UPDATE" != "$CURRENT_DATE" ]]; then
                    ${LOCAL_SCRIPT}
                fi
            fi
        </string>
    </array>
    <key>StartInterval</key>
    <integer>300</integer>    # Check every 5 minutes
    <key>ThrottleInterval</key>
    <integer>300</integer>    # Prevent rapid repeated runs
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>AbandonProcessGroup</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG_FILE</string>
    <key>StandardErrorPath</key>
    <string>$LOG_FILE</string>
</dict>
</plist>
EOF

# Set LaunchDaemon permissions
chown root:wheel "$LAUNCH_DAEMON_PATH"
chmod 644 "$LAUNCH_DAEMON_PATH"

# Verify LaunchDaemon
echo "Verifying LaunchDaemon..."
plutil -lint "$LAUNCH_DAEMON_PATH"

# Load LaunchDaemon
echo "Loading LaunchDaemon..."
launchctl unload "$LAUNCH_DAEMON_PATH" 2>/dev/null
launchctl bootstrap system "$LAUNCH_DAEMON_PATH"

# Run initial update
echo "Running initial update..."
"$INSTALLOMATOR" "$APP_NAME" NOTIFY="$NOTIFY" DEBUG="$DEBUG_MODE"

# Final verification
echo "Final verification:"
echo "1. LaunchDaemon exists: $([ -f "$LAUNCH_DAEMON_PATH" ] && echo "Yes" || echo "No")"
echo "2. Local script exists: $([ -f "$LOCAL_SCRIPT" ] && echo "Yes" || echo "No")"
echo "3. LaunchDaemon loaded: $(launchctl list | grep -q "com.jasonaflory.jamfautoupdatemanager.${APP_NAME}" && echo "Yes" || echo "No")"

# Add status file for Jamf reporting
DAEMON_LOADED=$(launchctl list | grep -q "com.jasonaflory.jamfautoupdatemanager.${APP_NAME}" && echo "true" || echo "false")
update_jamf_status "Complete" "$DAEMON_LOADED"

set +x
