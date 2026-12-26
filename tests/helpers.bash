# shellcheck shell=bash
# Helpers shared by the test files, read with "load helpers".

# refute <command...> — fails when the command succeeds. Use it instead of
# "! command", which errexit ignores: that can only fail a test as its last
# line. ("run !" does the same from bats 1.5; the suite supports 1.4.)
refute() {
    if "$@"; then
        echo "expected to fail: $*" >&2
        return 1
    fi
}
