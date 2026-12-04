#!/usr/bin/env bash

set -euo pipefail

# Locate the logging installer.
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOGGING_DIR="$(dirname "$TEST_DIR")"
INSTALLER="$LOGGING_DIR/install.sh"

# Create an isolated directory for testing.
WORK_DIR="$(mktemp -d)"

cleanup() {
    rm -rf -- "$WORK_DIR"
}

trap cleanup EXIT

PASSED=0
FAILED=0

pass() {
    printf 'PASS: %s\n' "$1"
    PASSED=$((PASSED + 1))
}

fail_test() {
    printf 'FAIL: %s\n' "$1"
    FAILED=$((FAILED + 1))
}

# Verify that the installer exists.
if [[ ! -f "$INSTALLER" ]]; then
    echo "ERROR: Installer not found."
    exit 1
fi

# Prepare isolated source and destination directories.
mkdir -p "$WORK_DIR/source"
mkdir -p "$WORK_DIR/destination"
mkdir -p "$WORK_DIR/bin"

echo "Installer test environment prepared."

# Extract only the installer functions and initial variables.
awk '
    /^# Verify operating system\./ {
        found = 1
        exit
    }
    { print }
    END {
        if (!found) exit 1
    }
' "$INSTALLER" > "$WORK_DIR/installer-functions.sh"

# Check that the extracted file contains the expected function.
if ! grep -q '^safe_install_file()' \
    "$WORK_DIR/installer-functions.sh"; then
    echo "ERROR: Installation function not found."
    exit 1
fi

echo "Installer functions extracted successfully."

# Mock install to avoid requiring root ownership.
cat > "$WORK_DIR/bin/install" <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|-g)
            shift 2
            ;;
        -m)
            mode="$2"
            shift 2
            ;;
        *)
            break
            ;;
    esac
done

cp "$1" "$2"
chmod "$mode" "$2"
EOF

chmod +x "$WORK_DIR/bin/install"

# Translate Linux stat syntax to macOS stat syntax.
cat > "$WORK_DIR/bin/stat" <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" == "Darwin" &&
      "$1" == "-c" &&
      "$2" == "%d:%i" ]]; then
    shift 2

    if [[ "${1:-}" == "--" ]]; then
        shift
    fi

    exec /usr/bin/stat -f '%d:%i' "$1"
fi

exec /usr/bin/stat "$@"
EOF

chmod +x "$WORK_DIR/bin/stat"

# Support Linux hard-link syntax during macOS testing.
cat > "$WORK_DIR/bin/ln" <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

if [[ "${1:-}" == "-T" ]]; then
    shift
fi

if [[ "${1:-}" == "--" ]]; then
    shift
fi

if [[ -e "$2" || -L "$2" ]]; then
    echo "Destination already exists." >&2
    exit 1
fi

exec /bin/ln "$1" "$2"
EOF

chmod +x "$WORK_DIR/bin/ln"

# Use mocked commands only within the test environment.
export PATH="$WORK_DIR/bin:$PATH"

# Load the extracted installer functions.
source "$WORK_DIR/installer-functions.sh"

echo "Installer functions loaded successfully."

# Test 1: Install a new file.
printf 'Synthetic monitoring script\n' \
    > "$WORK_DIR/source/test-script.sh"

safe_install_file \
    "$WORK_DIR/source/test-script.sh" \
    "$WORK_DIR/destination/test-script.sh" \
    0755

if [[ -f "$WORK_DIR/destination/test-script.sh" ]] &&
   [[ -x "$WORK_DIR/destination/test-script.sh" ]] &&
   cmp -s "$WORK_DIR/source/test-script.sh" \
          "$WORK_DIR/destination/test-script.sh"; then
    pass "New file installed correctly"
else
    fail_test "New file installation failed"
fi

# Test 2: Preserve an identical existing file.
original_id="$(stat -c '%d:%i' -- \
    "$WORK_DIR/destination/test-script.sh")"

safe_install_file \
    "$WORK_DIR/source/test-script.sh" \
    "$WORK_DIR/destination/test-script.sh" \
    0755

current_id="$(stat -c '%d:%i' -- \
    "$WORK_DIR/destination/test-script.sh")"

if [[ "$original_id" == "$current_id" ]]; then
    pass "Identical existing file preserved"
else
    fail_test "Existing file was replaced"
fi

# Test 3: Protect a conflicting existing file.
printf 'Existing configuration\n' \
    > "$WORK_DIR/destination/conflict.sh"

if (
    safe_install_file \
        "$WORK_DIR/source/test-script.sh" \
        "$WORK_DIR/destination/conflict.sh" \
        0755
) > "$WORK_DIR/conflict-test.log" 2>&1; then
    fail_test "Conflicting file was accepted"
else
    if [[ "$(cat "$WORK_DIR/destination/conflict.sh")" == \
          "Existing configuration" ]]; then
        pass "Conflicting existing file protected"
    else
        fail_test "Conflicting file was modified"
    fi
fi

# Extract the actual installer rollback function.
awk '
    /^cleanup_vector\(\) \{/ {
        capture = 1
    }
    capture {
        print
    }
    capture && /^}$/ {
        found = 1
        exit
    }
    END {
        if (!found) exit 1
    }
' "$INSTALLER" > "$WORK_DIR/rollback-function.sh"

source "$WORK_DIR/rollback-function.sh"

# Mock systemctl to prevent actual systemd operations.
cat > "$WORK_DIR/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

chmod +x "$WORK_DIR/bin/systemctl"

echo "Rollback function loaded successfully."

# Test 4: Roll back newly installed files after failure.
rollback_target="$WORK_DIR/destination/rollback-test.sh"

if (
    CREATED_FILES=()
    STAGED_FILES=()
    CREATED_FILE_IDS=()
    INSTALL_COMMITTED=false

    trap cleanup_vector EXIT

    safe_install_file \
        "$WORK_DIR/source/test-script.sh" \
        "$rollback_target" \
        0755

    fail "Simulated installation failure"
) > "$WORK_DIR/rollback-test.log" 2>&1; then
    fail_test "Simulated failure was not detected"
else
    if [[ ! -e "$rollback_target" && ! -L "$rollback_target" ]]; then
        pass "Failed installation rolled back"
    else
        fail_test "Rollback failed to remove installed file"
    fi
fi

# Test 5: Preserve a file replaced before rollback.
replacement_target="$WORK_DIR/destination/replacement.sh"

if (
    CREATED_FILES=()
    STAGED_FILES=()
    CREATED_FILE_IDS=()
    INSTALL_COMMITTED=false

    trap cleanup_vector EXIT

    safe_install_file \
        "$WORK_DIR/source/test-script.sh" \
        "$replacement_target" \
        0755

    # Replace the installed file with a different inode.
    printf 'Replacement configuration\n' \
        > "$WORK_DIR/replacement.tmp"

    mv -f "$WORK_DIR/replacement.tmp" "$replacement_target"

    fail "Simulated failure after file replacement"
) > "$WORK_DIR/replacement-test.log" 2>&1; then
    fail_test "Simulated failure was not detected"
else
    if [[ -f "$replacement_target" ]] &&
       [[ "$(cat "$replacement_target")" == "Replacement configuration" ]]; then
        pass "Replacement file preserved during rollback"
    else
        fail_test "Rollback removed or modified replacement file"
    fi
fi

# Test 6: Verify temporary staging files are removed.
remaining_staged="$(find "$WORK_DIR/destination" \
    -maxdepth 1 -name '.s44h-install.*' -print)"

if [[ -z "$remaining_staged" ]]; then
    pass "Temporary staging files cleaned up"
else
    fail_test "Temporary staging files remain"
fi

# Test 7: Install the new monitoring files.
mkdir -p "$WORK_DIR/integration/scripts"
mkdir -p "$WORK_DIR/integration/systemd"

for script in check-vector-drops.sh check-service-status.sh; do
    safe_install_file \
        "$LOGGING_DIR/scripts/$script" \
        "$WORK_DIR/integration/scripts/$script" \
        0755
done

for unit in \
    s44h-vector-monitor.service \
    s44h-vector-monitor.timer \
    s44h-service-check.service \
    s44h-service-check.timer; do

    safe_install_file \
        "$LOGGING_DIR/systemd/$unit" \
        "$WORK_DIR/integration/systemd/$unit" \
        0644
done

installed_count="$(find "$WORK_DIR/integration" \
    -type f | wc -l | tr -d '[:space:]')"

if [[ "$installed_count" == "6" ]]; then
    pass "All six new monitoring files installed"
else
    fail_test "Monitoring file installation incomplete"
fi

# Print final test results.
echo
echo "Installer test summary"
echo "----------------------"
printf 'Passed: %s\n' "$PASSED"
printf 'Failed: %s\n' "$FAILED"

if [[ "$FAILED" -gt 0 ]]; then
    exit 1
fi

echo "All installer tests passed."
exit 0