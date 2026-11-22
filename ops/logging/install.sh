#!/usr/bin/env bash

# s44h-cti logging installer
# For reviewed execution on Ubuntu as root.

set -u
set -o pipefail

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

# Verify root privileges.
if [[ "$EUID" -ne 0 ]]; then
    fail "This installer must be run as root."
fi

# Verify required commands.
for command_name in install systemctl systemd-analyze id cmp df awk tar mktemp sha256sum; do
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
    if [[ -n "${VECTOR_TMP_DIR:-}" && -d "$VECTOR_TMP_DIR" ]]; then
        rm -rf -- "$VECTOR_TMP_DIR"
    fi
}

trap cleanup_vector EXIT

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
for source_file in "$SOURCE_SCRIPT" "$SOURCE_SERVICE" "$SOURCE_TIMER"; do
    if [[ ! -f "$source_file" ]]; then
        fail "Missing required file: $source_file"
    fi
done

info "Disk-monitoring source files verified."


# Check for conflicting systemd units before installing anything.
for unit_name in s44h-disk-check.service s44h-disk-check.timer; do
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

# Protect existing monitoring script.
TARGET_SCRIPT="/usr/local/libexec/s44h/check-disk-usage.sh"

if [[ -e "$TARGET_SCRIPT" || -L "$TARGET_SCRIPT" ]]; then
    if [[ -L "$TARGET_SCRIPT" ]] ||
       [[ ! -f "$TARGET_SCRIPT" ]] ||
       ! cmp -s "$SOURCE_SCRIPT" "$TARGET_SCRIPT"; then
        fail "Existing monitoring script is unsafe or differs: $TARGET_SCRIPT. Manual review required."
    fi
fi

info "Existing monitoring script conflict check passed."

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
if ! "$VECTOR_BINARY" validate \
    --no-environment \
    --dangerously-allow-env-var-interpolation \
    "$VECTOR_CONFIG"; then
    fail "Vector configuration validation failed."
fi

info "Vector configuration validation passed."

# Install the verified Vector executable.
if ! install -D -o root -g root -m 0755 \
    "$VECTOR_BINARY" "$VECTOR_TARGET"; then
    fail "Failed to install Vector executable."
fi

info "Vector executable installed successfully."

# Install the Vector configuration.
if ! install -D -o root -g root -m 0644 \
    "$VECTOR_CONFIG" "$VECTOR_CONFIG_TARGET"; then
    fail "Failed to install Vector configuration."
fi

info "Vector configuration installed successfully."

# Install the Vector systemd service.
if ! install -D -o root -g root -m 0644 \
    "$VECTOR_SERVICE" "$VECTOR_SERVICE_TARGET"; then
    fail "Failed to install Vector systemd service."
fi

info "Vector systemd service installed successfully."

# Install the script with root ownership and executable permissions.
if ! install -D -o root -g root -m 0755 \
    "$SOURCE_SCRIPT" \
    /usr/local/libexec/s44h/check-disk-usage.sh; then
    fail "Failed to install disk-monitoring script."
fi

# Install systemd unit files.
if ! install -D -o root -g root -m 0644 \
    "$SOURCE_SERVICE" \
    /etc/systemd/system/s44h-disk-check.service; then
    fail "Failed to install disk-monitoring service."
fi

if ! install -D -o root -g root -m 0644 \
    "$SOURCE_TIMER" \
    /etc/systemd/system/s44h-disk-check.timer; then
    fail "Failed to install disk-monitoring timer."
fi

info "Disk-monitoring files installed successfully."

 # Reload systemd to recognize the installed unit files.
if ! systemctl daemon-reload; then
    fail "Failed to reload systemd."
fi

info "Systemd configuration reloaded."

# Verify the installed systemd unit files.
if ! systemd-analyze verify \
    /etc/systemd/system/s44h-vector.service \
    /etc/systemd/system/s44h-disk-check.service \
    /etc/systemd/system/s44h-disk-check.timer; then
    fail "Systemd unit verification failed."
fi

info "Systemd unit verification completed."