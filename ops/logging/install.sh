#!/usr/bin/env bash

# s44h-cti logging installer
# For reviewed execution on Ubuntu as root.

set -e
set -u
set -o pipefail

# Track files created during this installation attempt.
CREATED_FILES=()
STAGED_FILES=()
# Record the filesystem identity of files created by this installer.
declare -A CREATED_FILE_IDS=()
INSTALL_COMMITTED=false



# Record a destination only if it does not already exist.
track_new_file() {
    local target="$1"

    if [[ ! -e "$target" && ! -L "$target" ]]; then
        CREATED_FILES+=("$target")
    fi
}

# Install a file without overwriting an existing destination.
safe_install_file() {
    local source="$1"
    local target="$2"
    local mode="$3"
    local target_dir
    local staged_file

    target_dir="$(dirname -- "$target")"

    # Preserve an existing file if its contents already match.
    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" || ! -f "$target" ]]; then
            fail "Existing destination is unsafe: $target"
        fi

        if ! cmp -s "$source" "$target"; then
            fail "Existing destination differs: $target"
        fi

        info "Existing file matches; skipping: $target"
        return 0
    fi

    # Do not create directories implicitly.
    if [[ ! -d "$target_dir" || -L "$target_dir" ]]; then
        fail "Destination directory is missing or unsafe: $target_dir"
    fi

    # Stage a complete file in the destination directory.
    staged_file="$(mktemp "$target_dir/.s44h-install.XXXXXXXX")" ||
        fail "Could not create staging file in $target_dir"
    STAGED_FILES+=("$staged_file")

    if ! install -o root -g root -m "$mode" "$source" "$staged_file"; then
        rm -f -- "$staged_file"
        fail "Could not stage file: $target"
    fi


    # Record the staging file identity before publication.
    local staged_id

    if ! staged_id="$(stat -c '%d:%i' -- "$staged_file")"; then
        rm -f -- "$staged_file"
        fail "Could not determine staging file identity: $target"
    fi

    # Register rollback information before publication.
    CREATED_FILE_IDS["$target"]="$staged_id"
    CREATED_FILES+=("$target")

    # Publish without overwriting an existing destination.
    if ! ln -T -- "$staged_file" "$target"; then
        rm -f -- "$staged_file"
        fail "Destination already exists or cannot be created: $target"
    fi



    # Remove the temporary staging link.
    if ! rm -f -- "$staged_file"; then
        printf 'WARNING: Could not remove staging file: %s\n' "$staged_file" >&2
    fi

}

fail() {
    printf 'ERROR: %s\n' "$1" >&2
    exit 1
}

info() {
    printf 'INFO: %s\n' "$1"
}

# Verify operating system.
if [[ "$(uname -s)" != "Linux" ]]; then
    fail "This installer must run on Linux."
fi

# Verify CPU architecture.
if [[ "$(uname -m)" != "x86_64" ]]; then
    fail "This installer requires Linux x86_64."
fi

info "Linux x86_64 architecture verified."

# Verify root privileges.
if [[ "$EUID" -ne 0 ]]; then
    fail "This installer must be run as root."
fi

# Verify required commands.
for command_name in install systemctl systemd-analyze id cmp df awk tar mktemp sha256sum stat ln dirname rm curl; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        fail "Required command not found: $command_name"
    fi
done

# Verify the dedicated service account.
if ! id s44h-logs >/dev/null 2>&1; then
    fail "Required user s44h-logs does not exist."
fi

info "Prerequisite checks passed."



# Locate the directory containing this installer.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" ||
    fail "Cannot locate installer directory."

SOURCE_SCRIPT="$SCRIPT_DIR/scripts/check-disk-usage.sh"
SOURCE_SERVICE="$SCRIPT_DIR/systemd/s44h-disk-check.service"
SOURCE_TIMER="$SCRIPT_DIR/systemd/s44h-disk-check.timer"

# Vector dropped-event monitoring sources.
VECTOR_MONITOR_SCRIPT="$SCRIPT_DIR/scripts/check-vector-drops.sh"
VECTOR_MONITOR_SERVICE="$SCRIPT_DIR/systemd/s44h-vector-monitor.service"
VECTOR_MONITOR_TIMER="$SCRIPT_DIR/systemd/s44h-vector-monitor.timer"

# Application service monitoring sources.
SERVICE_CHECK_SCRIPT="$SCRIPT_DIR/scripts/check-service-status.sh"
SERVICE_CHECK_SERVICE="$SCRIPT_DIR/systemd/s44h-service-check.service"
SERVICE_CHECK_TIMER="$SCRIPT_DIR/systemd/s44h-service-check.timer"

# Vector installation sources.
VECTOR_VERSION="0.62.0"
VECTOR_SHA256="41fd728f007bbac1f5d12e9fcea569879d1fb8819f3b55f62c54173b3bc0a6f9"

VECTOR_ARCHIVE="$SCRIPT_DIR/vendor/vector-0.62.0-linux-x86_64.tar.gz"
VECTOR_SERVICE="$SCRIPT_DIR/systemd/s44h-vector.service"
VECTOR_CONFIG="$SCRIPT_DIR/vector.yaml"

# Verify Vector configuration and service files.
for source_file in "$VECTOR_SERVICE" "$VECTOR_CONFIG"; do
    if [[ ! -f "$source_file" ]]; then
        fail "Missing Vector source file: $source_file"
    fi
done

info "Vector configuration and service files verified."
# Validate systemd unit files before installation.
for unit_file in "$VECTOR_SERVICE" "$SOURCE_SERVICE" "$SOURCE_TIMER"; do
    if [[ ! -f "$unit_file" ]]; then
        fail "Missing systemd unit file: $unit_file"
    fi
done

info "Systemd unit source files verified."

# Verify the downloaded Vector archive before installation.
if [[ ! -f "$VECTOR_ARCHIVE" ]]; then
    fail "Vector archive missing: $VECTOR_ARCHIVE"
fi

if ! command -v sha256sum >/dev/null 2>&1; then
    fail "sha256sum is required to verify Vector."
fi

# Calculate and verify the Vector archive checksum.
actual_sha256="$(sha256sum "$VECTOR_ARCHIVE")" ||
    fail "Could not calculate Vector archive checksum."

actual_sha256="${actual_sha256%% *}"

if [[ "$actual_sha256" != "$VECTOR_SHA256" ]]; then
    fail "Vector archive SHA-256 verification failed."
fi

info "Vector archive SHA-256 verification passed."

# Verify archive paths before extraction.
if ! tar -tzf "$VECTOR_ARCHIVE" |
    awk '
        /^\// { bad = 1 }
        /(^|\/)\.\.(\/|$)/ { bad = 1 }
        END { exit bad }
    '; then
    fail "Vector archive contains unsafe paths."
fi

info "Vector archive path checks passed."

# Extract the verified Vector archive into a temporary directory.
VECTOR_TMP_DIR="$(mktemp -d)" ||
    fail "Could not create temporary directory for Vector."

# Remove temporary extraction files when the installer exits.
cleanup_vector() {
    local exit_status=$?
    local file expected_id current_id

    # Roll back newly created files if installation failed.
    if [[ "$exit_status" -ne 0 && "$INSTALL_COMMITTED" != true ]]; then
        for file in "${CREATED_FILES[@]}"; do
            expected_id="${CREATED_FILE_IDS[$file]:-}"

            if [[ -z "$expected_id" ]]; then
                continue
            fi

            if [[ ! -f "$file" || -L "$file" ]]; then
                continue
            fi

            if ! current_id="$(stat -c '%d:%i' -- "$file")"; then
                printf 'WARNING: Cannot inspect file: %s\n' "$file" >&2
                continue
            fi

            if [[ "$current_id" != "$expected_id" ]]; then
                printf 'WARNING: File changed; preserving: %s\n' "$file" >&2
                continue
            fi

            if ! rm -f -- "$file"; then
                printf 'WARNING: Rollback failed: %s\n' "$file" >&2
            fi
        done

        # Refresh systemd after rollback.
        if [[ ${#CREATED_FILES[@]} -gt 0 ]]; then
            if ! systemctl daemon-reload; then
                printf 'WARNING: systemd reload failed during rollback.\n' >&2
            fi
        fi
    fi

    # Clean up temporary staging files.
    local staged

    for staged in "${STAGED_FILES[@]}"; do
        if [[ -f "$staged" && ! -L "$staged" ]]; then
            if ! rm -f -- "$staged"; then
                printf 'WARNING: Could not remove staging file: %s\n' "$staged" >&2
            fi
        fi
    done

    # Remove temporary Vector extraction files.
    if [[ -n "${VECTOR_TMP_DIR:-}" && -d "$VECTOR_TMP_DIR" ]]; then
        if ! rm -rf -- "$VECTOR_TMP_DIR"; then
            printf 'WARNING: Could not remove temporary directory: %s\n' "$VECTOR_TMP_DIR" >&2
        fi
    fi

    return "$exit_status"
}

trap cleanup_vector EXIT

# Convert interruptions into failed exits so cleanup can run.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Extract only the verified Vector executable.
if ! tar -xzf "$VECTOR_ARCHIVE" \
    -C "$VECTOR_TMP_DIR" \
    --no-same-owner \
    --no-same-permissions \
    ./vector-x86_64-unknown-linux-musl/bin/vector; then
    fail "Failed to extract Vector executable."
fi

VECTOR_BINARY="$VECTOR_TMP_DIR/vector-x86_64-unknown-linux-musl/bin/vector"

if [[ ! -f "$VECTOR_BINARY" ||
      -L "$VECTOR_BINARY" ||
      ! -x "$VECTOR_BINARY" ]]; then
    fail "Vector executable is missing, is a symlink, or is not executable."
fi

info "Vector executable extracted successfully."

# Protect any existing Vector installation.
VECTOR_TARGET="/usr/local/bin/vector"

if [[ -e "$VECTOR_TARGET" || -L "$VECTOR_TARGET" ]]; then
    if [[ ! -f "$VECTOR_TARGET" || -L "$VECTOR_TARGET" ]]; then
        fail "Vector target is not a regular file: $VECTOR_TARGET"
    fi

    if ! cmp -s "$VECTOR_BINARY" "$VECTOR_TARGET"; then
        fail "Existing Vector binary differs. Manual review required: $VECTOR_TARGET"
    fi

    info "Existing Vector binary matches the verified release."
else
    info "No existing Vector binary found. Installation can proceed."
fi

# Check all required source files before installing anything.
for source_file in \
    "$SOURCE_SCRIPT" \
    "$SOURCE_SERVICE" \
    "$SOURCE_TIMER" \
    "$VECTOR_MONITOR_SCRIPT" \
    "$VECTOR_MONITOR_SERVICE" \
    "$VECTOR_MONITOR_TIMER" \
    "$SERVICE_CHECK_SCRIPT" \
    "$SERVICE_CHECK_SERVICE" \
    "$SERVICE_CHECK_TIMER"; do

    if [[ ! -f "$source_file" || -L "$source_file" ]]; then
        fail "Missing or unsafe source file: $source_file"
    fi
done

info "All monitoring source files verified."


# Check for conflicting systemd units before installing anything.
for unit_name in \
    s44h-disk-check.service \
    s44h-disk-check.timer \
    s44h-vector-monitor.service \
    s44h-vector-monitor.timer \
    s44h-service-check.service \
    s44h-service-check.timer; do
    target="/etc/systemd/system/$unit_name"

    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" ]] ||
            [[ ! -f "$target" ]] ||
            ! cmp -s "$SCRIPT_DIR/systemd/$unit_name" "$target"; then
            fail "Existing systemd unit is unsafe or differs: $target. Manual review required."
        fi
    fi
done

info "Existing systemd unit conflict checks passed."

# Protect any existing Vector systemd service.
VECTOR_SERVICE_TARGET="/etc/systemd/system/s44h-vector.service"

if [[ -e "$VECTOR_SERVICE_TARGET" || -L "$VECTOR_SERVICE_TARGET" ]]; then
    if [[ -L "$VECTOR_SERVICE_TARGET" ]] ||
       ! cmp -s "$VECTOR_SERVICE" "$VECTOR_SERVICE_TARGET"; then
        fail "Existing Vector service differs or is a symlink. Manual review required."
    fi
fi

info "Vector systemd service conflict check passed."

# Protect any existing Vector configuration.
VECTOR_CONFIG_TARGET="/etc/s44h-logging/vector.yaml"

if [[ -e "$VECTOR_CONFIG_TARGET" || -L "$VECTOR_CONFIG_TARGET" ]]; then
    if [[ -L "$VECTOR_CONFIG_TARGET" ]] ||
       ! cmp -s "$VECTOR_CONFIG" "$VECTOR_CONFIG_TARGET"; then
        fail "Existing Vector configuration differs or is a symlink. Manual review required."
    fi
fi

info "Vector configuration conflict check passed."

# Protect Grafana credentials.
GRAFANA_ENV_TARGET="/etc/s44h-logging/grafana.env"

if [[ -L "$GRAFANA_ENV_TARGET" ]]; then
    fail "Grafana credential file must not be a symlink."
fi

if [[ -e "$GRAFANA_ENV_TARGET" ]]; then
    if [[ ! -f "$GRAFANA_ENV_TARGET" ]]; then
        fail "Grafana credential path is not a regular file."
    fi

    info "Existing Grafana credential file detected; it will not be overwritten."
else
    fail "Grafana credentials are missing. Administrator must provision them securely before installation."
fi

# Protect existing monitoring scripts.
TARGET_SCRIPT="/usr/local/libexec/s44h/check-disk-usage.sh"
VECTOR_MONITOR_TARGET="/usr/local/libexec/s44h/check-vector-drops.sh"
SERVICE_CHECK_TARGET="/usr/local/libexec/s44h/check-service-status.sh"

for script_name in \
    check-disk-usage.sh \
    check-vector-drops.sh \
    check-service-status.sh; do

    source="$SCRIPT_DIR/scripts/$script_name"
    target="/usr/local/libexec/s44h/$script_name"

    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" ]] ||
           [[ ! -f "$target" ]] ||
           ! cmp -s "$source" "$target"; then
            fail "Existing monitoring script is unsafe or differs: $target. Manual review required."
        fi
    fi
done

info "Existing monitoring script conflict checks passed."

# Verify existing Grafana credential file security.
if [[ -f "$GRAFANA_ENV_TARGET" ]]; then
    credential_owner="$(stat -c '%U' "$GRAFANA_ENV_TARGET")" ||
        fail "Cannot determine Grafana credential owner."

    credential_mode="$(stat -c '%a' "$GRAFANA_ENV_TARGET")" ||
        fail "Cannot determine Grafana credential permissions."

    if [[ "$credential_owner" != "s44h-logs" ]]; then
        fail "Grafana credential file must be owned by s44h-logs."
    fi

    if [[ "$credential_mode" != "400" ]]; then
        fail "Grafana credential file must have permissions 0400."
    fi

    info "Grafana credential ownership and permissions verified."
fi

# Validate Vector configuration before installing files.
if ! GRAFANA_LOKI_URL=http://127.0.0.1:3100 \
     GRAFANA_LOKI_USER=test \
     GRAFANA_LOKI_TOKEN=test \
     "$VECTOR_BINARY" validate \
     --no-environment \
     --dangerously-allow-env-var-interpolation \
     "$VECTOR_CONFIG"; then
    fail "Vector configuration validation failed."
fi

info "Vector configuration validation passed."

# Install the verified Vector executable safely.
safe_install_file "$VECTOR_BINARY" "$VECTOR_TARGET" 0755

info "Vector executable installation completed."

# Install the Vector configuration safely.

safe_install_file "$VECTOR_CONFIG" "$VECTOR_CONFIG_TARGET" 0644

info "Vector configuration installation completed."

info "Vector configuration installed successfully."

# Install the Vector systemd service safely.
safe_install_file "$VECTOR_SERVICE" "$VECTOR_SERVICE_TARGET" 0644
info "Vector systemd service installation completed."

info "Vector systemd service installed successfully."

# Install the disk-monitoring script safely.
safe_install_file "$SOURCE_SCRIPT" "$TARGET_SCRIPT" 0755
info "Disk-monitoring script installation completed."

# Install the disk-monitoring service safely.
safe_install_file \
    "$SOURCE_SERVICE" \
    "/etc/systemd/system/s44h-disk-check.service" \
    0644

# Install the disk-monitoring timer safely.
safe_install_file \
    "$SOURCE_TIMER" \
    "/etc/systemd/system/s44h-disk-check.timer" \
    0644

info "Disk-monitoring files installed successfully."

# Install Vector dropped-event monitoring files.
safe_install_file \
    "$VECTOR_MONITOR_SCRIPT" \
    "$VECTOR_MONITOR_TARGET" \
    0755

safe_install_file \
    "$VECTOR_MONITOR_SERVICE" \
    "/etc/systemd/system/s44h-vector-monitor.service" \
    0644

safe_install_file \
    "$VECTOR_MONITOR_TIMER" \
    "/etc/systemd/system/s44h-vector-monitor.timer" \
    0644

info "Vector monitoring files installed successfully."

# Install application service monitoring files.
safe_install_file \
    "$SERVICE_CHECK_SCRIPT" \
    "$SERVICE_CHECK_TARGET" \
    0755

safe_install_file \
    "$SERVICE_CHECK_SERVICE" \
    "/etc/systemd/system/s44h-service-check.service" \
    0644

safe_install_file \
    "$SERVICE_CHECK_TIMER" \
    "/etc/systemd/system/s44h-service-check.timer" \
    0644

info "Application service monitoring files installed successfully."

 # Reload systemd to recognize the installed unit files.
if ! systemctl daemon-reload; then
    fail "Failed to reload systemd."
fi

info "Systemd configuration reloaded."

# Verify the installed systemd unit files.
# Verify the installed systemd unit files.
if ! systemd-analyze verify \
    /etc/systemd/system/s44h-vector.service \
    /etc/systemd/system/s44h-disk-check.service \
    /etc/systemd/system/s44h-disk-check.timer \
    /etc/systemd/system/s44h-vector-monitor.service \
    /etc/systemd/system/s44h-vector-monitor.timer \
    /etc/systemd/system/s44h-service-check.service \
    /etc/systemd/system/s44h-service-check.timer; then
    fail "Systemd unit verification failed."
fi

info "Systemd unit verification completed."

# Installation completed successfully.
INSTALL_COMMITTED=true

info "Installation completed successfully. Services were not started."