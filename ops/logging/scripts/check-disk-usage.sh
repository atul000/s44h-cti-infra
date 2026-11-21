
#!/usr/bin/env bash

# Check disk usage for the filesystem containing CTI data.

DATA_PATH="${1:-/opt/s44h-cti/data}"
THRESHOLD="${2:-80}"

if [[ ! "$THRESHOLD" =~ ^[0-9]+$ ]] || (( THRESHOLD > 100 )); then
    echo '{"level":"error","check":"disk-usage","message":"Invalid threshold"}'
    exit 2
fi

if [[ ! -d "$DATA_PATH" ]]; then
    echo '{"level":"error","check":"disk-usage","message":"Data directory does not exist"}'
    exit 2
fi

USAGE=$(df -P "$DATA_PATH" | awk 'NR==2 {gsub(/%/, "", $5); print $5}')

if [[ ! "$USAGE" =~ ^[0-9]+$ ]]; then
    echo '{"level":"error","check":"disk-usage","message":"Could not determine disk usage"}'
    exit 2
fi

if (( USAGE > THRESHOLD )); then
    printf '{"level":"warn","check":"disk-usage","usage_percent":%d,"threshold_percent":%d,"message":"Disk usage above threshold"}\n' "$USAGE" "$THRESHOLD"
    exit 1
fi

printf '{"level":"info","check":"disk-usage","usage_percent":%d,"threshold_percent":%d,"message":"Disk usage normal"}\n' "$USAGE" "$THRESHOLD"
exit 0
