#!/bin/zsh
# Script to monitor active update processes
# Place in /usr/local/Installomator/

MONITOR_DIR="/var/log/jamf-autoupdate-manager"
STATS_FILE="${MONITOR_DIR}/system_stats.log"
MAX_LOG_SIZE=1000  # Reduced from 10000
CHECK_INTERVAL=3600  # 1 hour

# Add random offset to prevent all machines checking at once
RANDOM_DELAY=$(( RANDOM % 900 ))  # 15-minute window
sleep $RANDOM_DELAY

# Function to show active updates
show_active_updates() {
    echo "Active Update Processes:"
    echo "======================="
    ps aux | grep "[a]pp_update_" | awk '{print $12 " (PID: " $2 ")"}'
    echo ""
}

# Function to show recent activity
show_recent_activity() {
    echo "Recent Update Activity (last hour):"
    echo "================================="
    find "$MONITOR_DIR" -name "*.log" -type f -exec grep "$(date -v-1H '+%Y-%m-%d %H:')" {} \;
    echo ""
}

# Function to show resource usage
show_resource_usage() {
    echo "Resource Usage by Update Processes:"
    echo "================================="
    ps aux | grep "[a]pp_update_" | awk '{printf "%-30s CPU: %4.1f%% MEM: %4.1f%%\n", $12, $3, $4}'
    echo ""
}

# Get system stats
get_system_stats() {
    # Only collect critical metrics
    CPU_USAGE=$(ps -A -o %cpu | awk '{s+=$1} END {print s}')
    if [ "$CPU_USAGE" -gt 80 ]; then
        echo "High CPU Usage: $CPU_USAGE%" >> "$STATS_FILE"
    fi
}

# Main loop
while true; do
    clear
    date
    echo ""
    show_active_updates
    show_resource_usage
    show_recent_activity
    sleep $(( RANDOM % 300 ))  # Random delay up to 5 minutes

    # Rotate log if too large
    if [ -f "$STATS_FILE" ]; then
        tail -n $MAX_LOG_SIZE "$STATS_FILE" > "$STATS_FILE.tmp"
        mv "$STATS_FILE.tmp" "$STATS_FILE"
        # Clean old logs
        find "$MONITOR_DIR" -name "*.log" -mtime +7 -delete
    fi

    # Get system stats
    get_system_stats
done 