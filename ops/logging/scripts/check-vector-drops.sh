#!/usr/bin/env bash

set -euo pipefail

METRICS_URL="http://127.0.0.1:9598/metrics"
SINK_NAME="grafana_loki"
STATE_DIR="${STATE_DIRECTORY:-/var/lib/s44h-vector-monitor}"
STATE_FILE="$STATE_DIR/discarded-events.count"

if ! metrics=$(curl -fsS --max-time 5 "$METRICS_URL"); then
    echo '{"level":"error","check":"vector-drops","message":"Unable to retrieve Vector metrics"}'
    exit 2
fi

# Verify that Loki buffer metrics are available.
if ! awk -v sink="$SINK_NAME" '
    /^vector_buffer_received_events_total\{/ &&
    index($0, "component_id=\"" sink "\"") {
        found = 1
    }
    END {
        exit !found
    }
' <<< "$metrics"; then
    echo '{"level":"error","check":"vector-drops","message":"Loki buffer metrics unavailable"}'
    exit 2
fi

# Count discarded events from the Loki buffer only.
dropped_events=$(printf '%s\n' "$metrics" | awk -v sink="$SINK_NAME" '
    /^vector_buffer_discarded_events_total\{/ &&
    index($0, "component_id=\"" sink "\"") {
        total += $2
    }
    END {
        printf "%.0f", total
    }
')

previous_count=0
counter_reset=false

if [[ -f "$STATE_FILE" ]]; then
    previous_count=$(cat "$STATE_FILE")

    if [[ ! "$previous_count" =~ ^[0-9]+$ ]]; then
        echo '{"level":"error","check":"vector-drops","message":"Invalid saved counter"}'
        exit 2
    fi
fi

# Handle counter resets after a Vector restart.
if (( dropped_events < previous_count )); then
    previous_count=0
    counter_reset=true
fi

new_drops=$((dropped_events - previous_count))

# Save the latest counter atomically.
umask 077
mkdir -p "$STATE_DIR"

temp_file=$(mktemp "$STATE_DIR/.counter.XXXXXX")
trap 'rm -f "$temp_file"' EXIT

printf '%s\n' "$dropped_events" > "$temp_file"
mv -f "$temp_file" "$STATE_FILE"

# Report new dropped events.
level="info"

if (( new_drops > 0 )); then
    level="warn"
fi

printf '{"level":"%s","check":"vector-drops","discarded_events_total":%s,"new_drops":%s,"counter_reset":%s}\n' \
    "$level" "$dropped_events" "$new_drops" "$counter_reset"