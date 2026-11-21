
#!/usr/bin/env bash

# Check disk usage for the filesystem containing the CTI data directory.

DATA_PATH="${1:-/opt/s44h-cti/data}"
THRESHOLD="${2:-80}"

if [[ ! -d "$DATA_PATH" ]]; then
    echo "ERROR: Data directory does not exist: $DATA_PATH"
    exit 2
fi

USAGE=$(df -P "$DATA_PATH" | awk 'NR==2 {gsub(/%/, "", $5); print $5}')

if [[ ! "$USAGE" =~ ^[0-9]+$ ]]; then
    echo "ERROR: Could not determine filesystem usage."
    exit 2
fi

if (( USAGE >= THRESHOLD )); then
    echo "ALERT: Disk usage is ${USAGE}% (threshold: ${THRESHOLD}%)."
    exit 1
fi

echo "OK: Disk usage is ${USAGE}% (threshold: ${THRESHOLD}%)."
exit 0
