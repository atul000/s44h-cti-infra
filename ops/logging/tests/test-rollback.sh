#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

INSTALLER="ops/logging/install.sh"

# Extract only the required installer functions.
awk '
/^(safe_install_file|cleanup_vector|fail|info)\(\) \{/ {
    capture=1
}
capture { print }
capture && /^}$/ { capture=0 }
' "$INSTALLER" > "$TEST_DIR/functions.sh"

source "$TEST_DIR/functions.sh"

CREATED_FILES=()
STAGED_FILES=()
declare -A CREATED_FILE_IDS=()
INSTALL_COMMITTED=false

# Mock systemctl to avoid system-level changes.
systemctl() {
    echo "MOCK: systemctl $*"
}

# Use current user ownership for local testing.
install() {
    shift 4
    command install "$@"
}

# Test installation of a new file.
printf 'test content\n' > "$TEST_DIR/source.txt"

safe_install_file \
    "$TEST_DIR/source.txt" \
    "$TEST_DIR/target.txt" \
    0644

if cmp -s "$TEST_DIR/source.txt" "$TEST_DIR/target.txt"; then
    echo "PASS: New file installed correctly"
else
    echo "FAIL: File installation failed"
    exit 1
fi

# Test that an identical existing file is preserved.
original_id="$(stat -c '%d:%i' -- "$TEST_DIR/target.txt")"

safe_install_file \
    "$TEST_DIR/source.txt" \
    "$TEST_DIR/target.txt" \
    0644

current_id="$(stat -c '%d:%i' -- "$TEST_DIR/target.txt")"

if [[ "$original_id" == "$current_id" ]]; then
    echo "PASS: Existing identical file preserved"
else
    echo "FAIL: Existing file was replaced"
    exit 1
fi

# Test protection against overwriting different content.
printf 'existing content\n' > "$TEST_DIR/protected.txt"

if (
    safe_install_file \
        "$TEST_DIR/source.txt" \
        "$TEST_DIR/protected.txt" \
        0644
); then
    echo "FAIL: Installer allowed an overwrite"
    exit 1
fi

if [[ "$(cat "$TEST_DIR/protected.txt")" == "existing content" ]]; then
    echo "PASS: Existing different file protected"
else
    echo "FAIL: Existing file was modified"
    exit 1
fi

# Test rollback after a failed installation.
if (
    trap cleanup_vector EXIT

    safe_install_file \
        "$TEST_DIR/source.txt" \
        "$TEST_DIR/rollback.txt" \
        0644

    # Simulate an installation failure.
    exit 1
); then
    echo "FAIL: Expected installation failure"
    exit 1
fi

if [[ ! -e "$TEST_DIR/rollback.txt" &&
      -f "$TEST_DIR/protected.txt" ]]; then
    echo "PASS: Failed installation rolled back"
else
    echo "FAIL: Rollback did not work"
    exit 1
fi
# Test protection of a replaced destination file.
if (
    CREATED_FILES=()
    STAGED_FILES=()
    CREATED_FILE_IDS=()

    trap cleanup_vector EXIT

    safe_install_file \
        "$TEST_DIR/source.txt" \
        "$TEST_DIR/replaced.txt" \
        0644

    printf 'replacement content\n' > "$TEST_DIR/replacement.tmp"

    mv -f -- "$TEST_DIR/replacement.tmp" "$TEST_DIR/replaced.txt"

    exit 1
); then
    echo "FAIL: Expected installation failure"
    exit 1
fi

if [[ -f "$TEST_DIR/replaced.txt" ]] &&
   [[ "$(cat "$TEST_DIR/replaced.txt")" == "replacement content" ]]; then
    echo "PASS: Replacement file preserved"
else
    echo "FAIL: Replacement file protection failed"
    exit 1
fi

# Test temporary staging-file cleanup.
if (
    CREATED_FILES=()
    STAGED_FILES=()
    CREATED_FILE_IDS=()

    trap cleanup_vector EXIT

    staged_file="$TEST_DIR/.s44h-install.test"
    printf 'temporary staging content\n' > "$staged_file"

    STAGED_FILES+=("$staged_file")

    # Simulate installation failure.
    exit 1
); then
    echo "FAIL: Expected installation failure"
    exit 1
fi

if [[ ! -e "$TEST_DIR/.s44h-install.test" ]]; then
    echo "PASS: Temporary staging file cleaned up"
else
    echo "FAIL: Temporary staging file remains"
    exit 1
fi
