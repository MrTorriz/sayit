#!/usr/bin/env bats
# Tests for bin/sayit — the orchestrator/state machine. Runs against a
# sandboxed copy of bin/ where every side-effectful helper (sayit-bt,
# sayit-record, sayit-transcribe, sayit-inject, sayit-indicator) is replaced
# by a stub, and all state lives in temporary XDG directories. No real
# microphone, Bluetooth, clipboard, daemon or user data is ever touched.

load helpers

setup() {
    # The Linux code path on any host: the scripts branch on OSTYPE, which
    # bash takes from the environment. tests/mac.bats covers macOS.
    export OSTYPE=linux-gnu
    SANDBOX="$BATS_TEST_TMPDIR/sandbox"
    mkdir -p "$SANDBOX"
    cp -r "$BATS_TEST_DIRNAME/../bin" "$SANDBOX/bin"

    export HOME="$BATS_TEST_TMPDIR/home"
    export XDG_DATA_HOME="$HOME/.local/share"
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run"
    mkdir -p "$XDG_RUNTIME_DIR" "$XDG_DATA_HOME" "$HOME"

    # Control dir: stubs read flags from and append logs to it.
    export STUB_CTL="$BATS_TEST_TMPDIR/ctl"
    mkdir -p "$STUB_CTL"
    export STUB_LOG="$STUB_CTL/stub.log"
    : > "$STUB_LOG"

    # notify-send stub on PATH (sayit resolves it with command -v).
    STUBBIN="$BATS_TEST_TMPDIR/stubbin"
    mkdir -p "$STUBBIN"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$STUB_CTL/notify.log"\n' > "$STUBBIN/notify-send"
    chmod +x "$STUBBIN/notify-send"
    export PATH="$STUBBIN:$PATH"

    # Stub: sayit-bt — logs up/down, prints a source name on up.
    cat > "$SANDBOX/bin/sayit-bt" <<'EOF'
#!/usr/bin/env bash
echo "bt $1" >> "$STUB_LOG"
if [[ "$1" == up ]]; then
    [[ -f "$STUB_CTL/bt.sleep" ]] && sleep "$(cat "$STUB_CTL/bt.sleep")"
    # Injection point for a run directory that turns unwritable mid-start:
    # bt up is the last step before the recorder is spawned.
    [[ -f "$STUB_CTL/bt.freeze_rundir" ]] && chmod 500 "$XDG_RUNTIME_DIR"
    echo "stub-source"
fi
exit 0
EOF

    # Stub: sayit-record — writes START, then FINAL on SIGINT after a short
    # flush delay (models pw-record finalizing the WAV header).
    cat > "$SANDBOX/bin/sayit-record" <<'EOF'
#!/usr/bin/env bash
OUT="$1"
trap 'sleep 0.2; printf "FINAL" >> "$OUT"; exit 0' INT TERM
printf 'START ' > "$OUT"
echo "record start $OUT" >> "$STUB_LOG"
if [[ -f "$STUB_CTL/record.die" ]]; then exit 1; fi
while :; do sleep 0.05; done
EOF

    # Stub: sayit-transcribe — by default echoes the WAV content (so a test
    # can prove stop waited for FINAL); overridable via control files.
    cat > "$SANDBOX/bin/sayit-transcribe" <<'EOF'
#!/usr/bin/env bash
echo "transcribe $1" >> "$STUB_LOG"
[[ -f "$STUB_CTL/transcribe.sleep" ]] && sleep "$(cat "$STUB_CTL/transcribe.sleep")"
if [[ -f "$STUB_CTL/transcribe.fail" ]]; then echo "stub transcription error" >&2; exit 1; fi
if [[ -f "$STUB_CTL/transcribe.empty" ]]; then exit 0; fi
if [[ -f "$STUB_CTL/transcribe.text" ]]; then cat "$STUB_CTL/transcribe.text"; exit 0; fi
tr '\n' ' ' < "$1"
EOF

    # Stub: sayit-inject — logs the injected text, exit code controllable.
    cat > "$SANDBOX/bin/sayit-inject" <<'EOF'
#!/usr/bin/env bash
if (( $# )); then text="$1"; echo "argv" >> "$STUB_CTL/inject.argv"; else text=$(cat); fi
printf '%s\n' "$text" >> "$STUB_CTL/inject.log"
echo "inject" >> "$STUB_LOG"
[[ -f "$STUB_CTL/inject.fail" ]] && exit 1
[[ -f "$STUB_CTL/inject.exit" ]] && exit "$(cat "$STUB_CTL/inject.exit")"
exit 0
EOF

    # Stub: sayit-indicator — logs show/hide with all arguments, so source
    # forwarding is verifiable.
    cat > "$SANDBOX/bin/sayit-indicator" <<'EOF'
#!/usr/bin/env bash
echo "indicator $*" >> "$STUB_LOG"
exit 0
EOF

    chmod +x "$SANDBOX/bin/"sayit-{bt,record,transcribe,inject,indicator}

    SAYIT="$SANDBOX/bin/sayit"
    SESSION="$XDG_RUNTIME_DIR/sayit.session"
    INTENT="$XDG_RUNTIME_DIR/sayit.starting"
    HIST_FILE="$XDG_DATA_HOME/sayit/history.jsonl"
}

teardown() {
    pkill -f "$SANDBOX/bin/sayit-record" 2>/dev/null || true
    sleep 0.3
}

session_pid() { cut -f1 "$SESSION"; }
session_wav() { cut -f2 "$SESSION"; }

@test "start creates a session with a live recorder and a unique WAV" {
    run "$SAYIT" start
    [ "$status" -eq 0 ]
    [ -f "$SESSION" ]
    pid=$(session_pid); wav=$(session_wav)
    kill -0 "$pid"
    [[ "$wav" == "$XDG_RUNTIME_DIR"/sayit-*.wav ]]
    [ -f "$wav" ]
    [ ! -f "$INTENT" ]
    grep -q "Recording" "$STUB_CTL/notify.log"
    # Without installed theme icons the notifications use the generic icon.
    grep -q -- "-i audio-input-microphone" "$STUB_CTL/notify.log"
    "$SAYIT" cancel
}

@test "indicator is shown only after the recorder is live, after the BT switch" {
    "$SAYIT" start
    grep -n "" "$STUB_LOG" > "$STUB_CTL/order"
    bt_line=$(grep -n "bt up" "$STUB_CTL/order" | head -1 | cut -d: -f1)
    rec_line=$(grep -n "record start" "$STUB_CTL/order" | head -1 | cut -d: -f1)
    ind_line=$(grep -n "indicator show" "$STUB_CTL/order" | head -1 | cut -d: -f1)
    [ -n "$ind_line" ]
    [ "$bt_line" -lt "$rec_line" ]
    [ "$rec_line" -lt "$ind_line" ]
    # The recording source must reach the indicator (and thus the meter),
    # so the meter listens to the SAME microphone as the recording.
    grep -q "indicator show stub-source" "$STUB_LOG"
    "$SAYIT" cancel
}

@test "a configured AUDIO_SOURCE is used directly and leaves Bluetooth alone" {
    # A dedicated microphone must never drag a connected headset into its
    # call profile: that wrecks playback and captures the wrong mic.
    printf 'AUDIO_SOURCE="alsa_input.usb-Test_Mic-00.mono-fallback"\n' > "$SANDBOX/.env"
    "$SAYIT" start
    refute grep -q "bt up" "$STUB_LOG"
    grep -q "indicator show alsa_input.usb-Test_Mic-00.mono-fallback" "$STUB_LOG"
    "$SAYIT" cancel
}

@test "without AUDIO_SOURCE the Bluetooth switch still runs" {
    "$SAYIT" start
    grep -q "bt up" "$STUB_LOG"
    "$SAYIT" cancel
}

@test "feedback toggles are delegated to sayit-indicator, which is always dispatched" {
    # The RECORDING_INDICATOR/RECORDING_METER toggles live inside
    # sayit-indicator (tested in indicator.bats); sayit must dispatch
    # regardless so hide always reaches a running meter.
    RECORDING_INDICATOR=0 RECORDING_METER=0 "$SAYIT" start
    grep -q "indicator show" "$STUB_LOG"
    RECORDING_INDICATOR=0 RECORDING_METER=0 "$SAYIT" stop
    grep -q "indicator hide" "$STUB_LOG"
}

@test "notifications use the sayit mark icon when the theme icons are installed" {
    mkdir -p "$XDG_DATA_HOME/icons/hicolor/scalable/apps"
    touch "$XDG_DATA_HOME/icons/hicolor/scalable/apps/sayit.svg"
    # Deterministic portal answer (dark scheme) instead of the real gdbus.
    printf '#!/usr/bin/env bash\n[[ "$*" == *color-scheme* ]] && echo "(<<uint32 1>>,)"\nexit 0\n' > "$STUBBIN/gdbus"
    chmod +x "$STUBBIN/gdbus"
    "$SAYIT" start
    grep -q -- "-i sayit sayit" "$STUB_CTL/notify.log"
    "$SAYIT" cancel
}

@test "second start while recording is a guarded no-op" {
    "$SAYIT" start
    pid1=$(session_pid)
    run "$SAYIT" start
    [ "$status" -eq 0 ]
    [ "$(session_pid)" = "$pid1" ]
    [ "$(grep -c 'record start' "$STUB_LOG")" -eq 1 ]
    grep -q "Already recording" "$STUB_CTL/notify.log"
    "$SAYIT" cancel
}

@test "stop waits for WAV finalization before transcribing" {
    "$SAYIT" start
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    # The transcribe stub echoes the WAV content: FINAL is only present if
    # stop actually waited for the recorder's SIGINT flush to complete.
    grep -q "START FINAL" "$STUB_CTL/inject.log"
    [ ! -f "$SESSION" ]
    grep -q "indicator hide" "$STUB_LOG"
    grep -q "bt down" "$STUB_LOG"
    # The text reached sayit-inject on stdin, never in argv.
    [ ! -f "$STUB_CTL/inject.argv" ]
}

@test "stop appends exactly one valid JSON history line" {
    "$SAYIT" start
    "$SAYIT" stop
    [ "$(wc -l < "$HIST_FILE")" -eq 1 ]
    python3 - "$HIST_FILE" <<'PYEOF'
import json, sys
d = json.loads(open(sys.argv[1]).readline())
assert isinstance(d["seconds"], (int, float)) and d["seconds"] >= 0, d
assert d["words"] >= 1
assert "START" in d["text"]
assert isinstance(d["latency"], (int, float)) and d["latency"] >= 0, d
assert "app" not in d, d
PYEOF
}

@test "history names the app from SAYIT_APP, on one line and without a failed paste's latency" {
    "$SAYIT" start
    SAYIT_APP=$'Text\n  Edit' "$SAYIT" stop
    : > "$STUB_CTL/inject.fail"
    "$SAYIT" start
    "$SAYIT" stop || true
    python3 - "$HIST_FILE" <<'PYEOF'
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
assert lines[0]["app"] == "Text Edit", lines[0]
assert "latency" in lines[0], lines[0]
assert len(lines) == 2, lines
assert "latency" not in lines[1], lines[1]
PYEOF
}

@test "history JSON survives quotes and newlines in the text" {
    printf 'he said "hej"\noch\tmer' > "$STUB_CTL/transcribe.text"
    "$SAYIT" start
    "$SAYIT" stop
    python3 - "$HIST_FILE" <<'PYEOF'
import json, sys
d = json.loads(open(sys.argv[1]).readline())
assert 'he said "hej"' in d["text"], d
PYEOF
}

@test "history survives a Swedish decimal-comma locale" {
    if ! locale -a 2>/dev/null | grep -qi 'sv_SE.utf8'; then
        skip "sv_SE.utf8 locale not generated on this system"
    fi
    LC_ALL=sv_SE.utf8 "$SAYIT" start
    LC_ALL=sv_SE.utf8 "$SAYIT" stop
    [ -s "$HIST_FILE" ]
    python3 -c "import json,sys; json.loads(open(sys.argv[1]).readline())" "$HIST_FILE"
}

@test "stop with no recording notifies and exits 0 without waiting" {
    start=$(date +%s)
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    (( $(date +%s) - start < 2 ))
    grep -q "No recording in progress" "$STUB_CTL/notify.log"
    [ ! -f "$STUB_CTL/inject.log" ]
}

@test "race guard: stop waits while a start is still in flight" {
    echo 1.0 > "$STUB_CTL/bt.sleep"
    "$SAYIT" start &
    start_job=$!
    sleep 0.4   # release arrives while start is still in the BT switch
    run "$SAYIT" stop
    wait "$start_job" 2>/dev/null || true
    [ "$status" -eq 0 ]
    grep -q "transcribe" "$STUB_LOG"
    grep -q "START FINAL" "$STUB_CTL/inject.log"
    [ ! -f "$SESSION" ]
}

@test "double stop: exactly one wins, both exit 0" {
    "$SAYIT" start
    "$SAYIT" stop &
    s1=$!
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    wait "$s1"
    [ "$(grep -c . "$STUB_CTL/inject.log")" -eq 1 ]
    [ "$(wc -l < "$HIST_FILE")" -eq 1 ]
}

@test "back-to-back: a new start during slow transcription is not clobbered" {
    "$SAYIT" start
    wav1=$(session_wav)
    echo 1 > "$STUB_CTL/transcribe.sleep"
    "$SAYIT" stop &
    stop_job=$!
    sleep 0.4   # stop is now inside its slow transcription
    rm -f "$STUB_CTL/transcribe.sleep"
    "$SAYIT" start
    [ -f "$SESSION" ]
    wav2=$(session_wav)
    [ "$wav1" != "$wav2" ]
    [ -f "$wav2" ]        # session 2's WAV must not be deleted by stop 1
    wait "$stop_job"
    grep -q "START FINAL" "$STUB_CTL/inject.log"   # session 1's audio intact
    "$SAYIT" cancel
}

@test "empty transcription: no injection, no history line" {
    touch "$STUB_CTL/transcribe.empty"
    "$SAYIT" start
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    [ ! -f "$STUB_CTL/inject.log" ]
    [ ! -s "$HIST_FILE" ]
    grep -q "Empty result" "$STUB_CTL/notify.log"
}

@test "transcription failure is reported as a failure, not as empty" {
    touch "$STUB_CTL/transcribe.fail"
    "$SAYIT" start
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    grep -q "Transcription failed" "$STUB_CTL/notify.log"
    refute grep -q "Empty result" "$STUB_CTL/notify.log"
    [ -s "$XDG_RUNTIME_DIR/sayit-last-error.log" ]
}

@test "injection failure still appends history and notifies" {
    touch "$STUB_CTL/inject.fail"
    "$SAYIT" start
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    grep -q "Injection failed" "$STUB_CTL/notify.log"
    [ "$(wc -l < "$HIST_FILE")" -eq 1 ]
}

@test "HISTORY=0 keeps the numbers of a dictation and not a word of it" {
    printf 'HISTORY=0\n' > "$SANDBOX/.env"
    printf 'helt hemligt diktat' > "$STUB_CTL/transcribe.text"
    "$SAYIT" start
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    [ "$(cat "$STUB_CTL/inject.log")" = "helt hemligt diktat" ]
    python3 - "$HIST_FILE" <<'PYEOF'
import json, sys
d = json.loads(open(sys.argv[1]).readline())
assert d["words"] == 3 and "seconds" in d and "latency" in d, d
assert "text" not in d, d
PYEOF
    # Nor is it anywhere else that outlives the dictation.
    run grep -rl "hemligt" "$XDG_RUNTIME_DIR" "$XDG_DATA_HOME"
    [ -z "$output" ]
}

@test "HISTORY_TEXT_DAYS from .env applies as a dictation is written" {
    printf 'HISTORY_TEXT_DAYS="30"\n' > "$SANDBOX/.env"
    mkdir -p "$(dirname "$HIST_FILE")"
    printf '{"time": "2020-01-01T10:00:00", "seconds": 1, "words": 2, "text": "gammal text"}\n' > "$HIST_FILE"
    "$SAYIT" start
    "$SAYIT" stop
    [ "$(head -n 1 "$HIST_FILE")" = '{"time": "2020-01-01T10:00:00", "seconds": 1, "words": 2}' ]
    [[ "$(tail -n 1 "$HIST_FILE")" == *'"text": "START FINAL'* ]]
}

@test "with HISTORY=0 a failed injection never points at a history without the text" {
    printf 'HISTORY=0\n' > "$SANDBOX/.env"
    echo 4 > "$STUB_CTL/inject.exit"
    "$SAYIT" start
    "$SAYIT" stop
    grep -q "the text is on the clipboard" "$STUB_CTL/notify.log"
    echo 1 > "$STUB_CTL/inject.exit"
    "$SAYIT" start
    "$SAYIT" stop
    grep -q "Injection failed, and the text is not kept" "$STUB_CTL/notify.log"
    run grep "sayit-history --inject" "$STUB_CTL/notify.log"
    [ -z "$output" ]
    [ "$(wc -l < "$HIST_FILE")" -eq 2 ]
}

@test "cancel discards the session without transcribing" {
    "$SAYIT" start
    wav=$(session_wav)
    run "$SAYIT" cancel
    [ "$status" -eq 0 ]
    [ ! -f "$SESSION" ]
    [ ! -f "$wav" ]
    refute grep -q "transcribe" "$STUB_LOG"
    grep -q "bt down" "$STUB_LOG"
    grep -q "indicator hide" "$STUB_LOG"
    grep -q "cancelled" "$STUB_CTL/notify.log"
}

@test "cancel during an in-flight start waits and then discards" {
    echo 1.0 > "$STUB_CTL/bt.sleep"
    "$SAYIT" start &
    start_job=$!
    sleep 0.4
    run "$SAYIT" cancel
    wait "$start_job" 2>/dev/null || true
    [ "$status" -eq 0 ]
    [ ! -f "$SESSION" ]
    refute grep -q "transcribe" "$STUB_LOG"
    # No orphaned recorder may remain
    ! pgrep -f "$SANDBOX/bin/sayit-record" >/dev/null
}

@test "stale session with a dead PID is cleaned up by start" {
    printf '99999999\t%s\tnope\n' "$XDG_RUNTIME_DIR/sayit-stale.wav" > "$SESSION"
    touch "$XDG_RUNTIME_DIR/sayit-stale.wav"
    run "$SAYIT" start
    [ "$status" -eq 0 ]
    [ ! -f "$XDG_RUNTIME_DIR/sayit-stale.wav" ]
    pid=$(session_pid)
    kill -0 "$pid"
    "$SAYIT" cancel
}

@test "a recycled PID belonging to another process is never signalled" {
    sleep 30 &
    other=$!
    printf '%s\t%s\t1\n' "$other" "$XDG_RUNTIME_DIR/sayit-x.wav" > "$SESSION"
    touch "$XDG_RUNTIME_DIR/sayit-x.wav"
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    kill -0 "$other"   # the innocent process must still be alive
    kill "$other" 2>/dev/null || true
}

@test "recorder spawn failure cleans up and reports" {
    touch "$STUB_CTL/record.die"
    run "$SAYIT" start
    [ "$status" -eq 1 ]
    [ ! -f "$SESSION" ]
    [ ! -f "$INTENT" ]
    grep -q "bt down" "$STUB_LOG"
    grep -q "failed to start" "$STUB_CTL/notify.log"
    ! grep -q "indicator show" "$STUB_LOG"
}

@test "toggle starts when idle and stops when recording" {
    "$SAYIT" toggle
    [ -f "$SESSION" ]
    "$SAYIT" toggle
    [ ! -f "$SESSION" ]
    grep -q "START FINAL" "$STUB_CTL/inject.log"
}

@test "unknown argument exits 1" {
    run "$SAYIT" bogus
    [ "$status" -eq 1 ]
}

@test "an intent marker from a crashed start is cleared, not waited on" {
    echo 99999999 > "$INTENT"   # owner PID that cannot exist
    start=$(date +%s)
    run "$SAYIT" stop
    [ "$status" -eq 0 ]
    (( $(date +%s) - start < 2 ))
    [ ! -f "$INTENT" ]
    grep -q "No recording in progress" "$STUB_CTL/notify.log"
}

@test "start reclaims a dead intent immediately" {
    echo 99999999 > "$INTENT"
    run "$SAYIT" start
    [ "$status" -eq 0 ]
    [ -f "$SESSION" ]
    "$SAYIT" cancel
}

@test "notification text is markup-escaped" {
    printf 'x < y & z' > "$STUB_CTL/transcribe.text"
    "$SAYIT" start
    "$SAYIT" stop
    grep -q 'x &lt; y &amp; z' "$STUB_CTL/notify.log"
}

@test "a session file that cannot be written stops the recorder instead of orphaning it" {
    # A recorder no session names holds the microphone until its own time cap
    # expires, and nothing can find it to stop it earlier. The write happens
    # under set -e, so a full or read-only run directory would otherwise abort
    # start with the recorder already spawned and disowned.
    touch "$STUB_CTL/bt.freeze_rundir"
    run "$SAYIT" start
    chmod 700 "$XDG_RUNTIME_DIR"
    [ "$status" -eq 1 ]
    [ ! -f "$SESSION" ]
    [ -z "$(pgrep -f "$SANDBOX/bin/sayit-record" || true)" ]
    grep -q "Recording failed to start" "$STUB_CTL/notify.log"
}

@test "SEGMENT_WHILE_RECORDING changes nothing on Linux: the recording is transcribed whole" {
    # Only macOS's sayit-rec can cut; pw-record is never asked to, and no
    # worker or state file appears.
    sed -i.bak 's|^OUT="\$1"$|OUT="$1"; echo "segments ${SAYIT_SEGMENTS-unset}" >> "$STUB_LOG"|' \
        "$SANDBOX/bin/sayit-record"
    export SEGMENT_WHILE_RECORDING=1
    "$SAYIT" start
    wav=$(session_wav)
    "$SAYIT" stop
    grep -q '^segments unset$' "$STUB_LOG"
    grep -q "^transcribe $wav$" "$STUB_LOG"
    [ -z "$(find "$XDG_RUNTIME_DIR" -name '*.segments*' -o -name '*-part-*')" ]
    [ "$(cat "$STUB_CTL/inject.log")" = "START FINAL" ]
}
