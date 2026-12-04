#!/usr/bin/env bash

set -euo pipefail

services=(
    "s44h-cti.service"
    "s44h-middleware.service"
)

for service in "${services[@]}"; do
    status=$(systemctl is-active "$service" 2>/dev/null) || true

    level="error"

    if [[ "$status" == "active" ]]; then
        level="info"
    fi

    printf '{"level":"%s","check":"service-status","target_service":"%s","status":"%s"}\n' \
        "$level" "$service" "${status:-unknown}"
done