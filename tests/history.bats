#!/usr/bin/env bats
# Tests for bin/sayit-history. Runs against a sandboxed copy of bin/ (without
# any .env) and with XDG paths inside the test tmpdir, so the developer's real
# history is never read or modified.

setup() {
    SANDBOX="$BATS_TEST_TMPDIR/sandbox"
    mkdir -p "$SANDBOX"
    cp -r "$BATS_TEST_DIRNAME/../bin" "$SANDBOX/bin"
    export HOME="$BATS_TEST_TMPDIR/home"
    export XDG_DATA_HOME="$HOME/.local/share"
    export TYPING_WPM=40
    HISTORY="$SANDBOX/bin/sayit-history"
    HIST_FILE="$XDG_DATA_HOME/sayit/history.jsonl"
    mkdir -p "$(dirname "$HIST_FILE")"
}

# add_entry <iso-time> <seconds> <words> <text>
add_entry() {
    printf '{"time": "%s", "seconds": %s, "words": %s, "text": "%s"}\n' \
        "$1" "$2" "$3" "$4" >> "$HIST_FILE"
}

now() { date +%Y-%m-%dT%H:%M:%S; }

@test "empty history prints a friendly message" {
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [ "$output" = "Empty history" ]
}

@test "listing shows absolute line numbers" {
    add_entry "$(now)" 1 2 "first"
    add_entry "$(now)" 1 2 "second"
    add_entry "$(now)" 1 2 "third"
    run "$HISTORY" 2
    [ "${#lines[@]}" -eq 2 ]
    [[ "${lines[0]}" == "  2 "*"second"* ]]
    [[ "${lines[1]}" == "  3 "*"third"* ]]
}

@test "--stat sums words and computes time saved" {
    # 80 words in 60 s of speech; typing at 40 wpm would take 120 s -> 60 s saved
    add_entry "$(now)" 60 80 "a long dictation"
    run "$HISTORY" --stat
    [ "$status" -eq 0 ]
    [[ "$output" == *"Entries:         1"* ]]
    [[ "$output" == *"Total words:     80"* ]]
    [[ "$output" == *"(80 words/min spoken)"* ]]
    [[ "$output" == *"Time saved:      60s"* ]]
}

@test "--stat with a period excludes older entries" {
    add_entry "$(date -d '-2 days' +%Y-%m-%dT%H:%M:%S)" 10 20 "old"
    add_entry "$(now)" 10 20 "recent"
    run "$HISTORY" --stat 1d
    [[ "$output" == *"Entries:         1"* ]]
    [[ "$output" == *"Total words:     20"* ]]
}

@test "--stat rejects an invalid period" {
    add_entry "$(now)" 1 2 "text"
    run "$HISTORY" --stat 7x
    [ "$status" -eq 1 ]
}

@test "--copy sends the entry text to the clipboard" {
    add_entry "$(now)" 1 3 "kopiera åäö text"
    STUB="$BATS_TEST_TMPDIR/stub"
    mkdir -p "$STUB"
    printf '#!/usr/bin/env bash\ncat > "%s/clip"\n' "$STUB" > "$STUB/wl-copy"
    chmod +x "$STUB/wl-copy"
    PATH="$STUB:$PATH" run "$HISTORY" --copy 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"Copied to clipboard"* ]]
    [ "$(cat "$STUB/clip")" = "kopiera åäö text" ]
}

@test "--copy on a missing line fails" {
    run "$HISTORY" --copy 99
    [ "$status" -eq 1 ]
}

@test "--inject last re-sends the newest entry on stdin, never in argv" {
    add_entry "$(now)" 1 1 "first"
    add_entry "$(now)" 1 2 "senaste åäö"
    printf '\n' >> "$HIST_FILE"
    cat > "$SANDBOX/bin/sayit-inject" <<EOF
#!/usr/bin/env bash
printf '%s' "\$#" > "$BATS_TEST_TMPDIR/argc"
cat > "$BATS_TEST_TMPDIR/stdin"
EOF
    chmod +x "$SANDBOX/bin/sayit-inject"
    run "$HISTORY" --inject last
    [ "$status" -eq 0 ]
    [ "$(cat "$BATS_TEST_TMPDIR/stdin")" = "senaste åäö" ]
    [ "$(cat "$BATS_TEST_TMPDIR/argc")" = "0" ]
}

@test "--copy last on an empty history fails cleanly" {
    run "$HISTORY" --copy last
    [ "$status" -eq 1 ]
    [[ "$output" == *"Empty history"* ]]
}

@test "--clear empties the history" {
    add_entry "$(now)" 1 2 "text"
    run "$HISTORY" --clear
    [ "$status" -eq 0 ]
    [ ! -s "$HIST_FILE" ]
}

@test "rejects an unknown argument" {
    add_entry "$(now)" 1 2 "text"
    run "$HISTORY" --bogus
    [ "$status" -eq 1 ]
}

@test "a corrupt line does not break the listing; entries after it still show" {
    add_entry "$(now)" 1 2 "before"
    echo 'THIS IS NOT JSON {broken' >> "$HIST_FILE"
    add_entry "$(now)" 1 2 "after"
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "$output" == *before* ]]
    [[ "$output" == *after* ]]
    [[ "$output" != *Traceback* ]]
}

@test "a corrupt line does not break --stat" {
    add_entry "$(now)" 60 80 "healthy"
    echo '{truncated' >> "$HIST_FILE"
    run "$HISTORY" --stat
    [ "$status" -eq 0 ]
    [[ "$output" == *"Total words:     80"* ]]
    [[ "$output" != *Traceback* ]]
}

@test "corrupt lines are counted in a warning without leaking content" {
    add_entry "$(now)" 1 2 "fine"
    echo 'secret-looking {garbage' >> "$HIST_FILE"
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "$output" == *"corrupt"* ]]
    [[ "$output" != *"secret-looking"* ]]
}

@test "--copy on a corrupt line fails cleanly without a traceback" {
    echo 'not json' > "$HIST_FILE"
    run "$HISTORY" --copy 1
    [ "$status" -eq 1 ]
    [[ "$output" == *"Corrupt entry"* ]]
    [[ "$output" != *Traceback* ]]
}

@test "an entry missing optional keys does not crash the listing" {
    printf '{"time": "%s", "text": "no words key"}\n' "$(now)" >> "$HIST_FILE"
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "$output" == *"no words key"* ]]
}

@test "a valid-JSON non-object line is treated as corrupt" {
    add_entry "$(now)" 1 2 "fine"
    echo 'null' >> "$HIST_FILE"
    echo '[1, 2]' >> "$HIST_FILE"
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "$output" == *fine* ]]
    [[ "$output" == *corrupt* ]]
    run "$HISTORY" --stat
    [ "$status" -eq 0 ]
    [[ "$output" != *Traceback* ]]
}

@test "a long entry is shortened with an ellipsis, not silently cut" {
    long=$(printf 'wordy%.0s ' $(seq 1 30))
    add_entry "$(now)" 5 30 "${long% }"
    run "$HISTORY" 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"…"* ]]
}

@test "an entry that fits is printed whole, with no ellipsis" {
    add_entry "$(now)" 2 4 "short enough to fit"
    run "$HISTORY" 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"short enough to fit"* ]]
    [[ "$output" != *"…"* ]]
}

@test "the shortened line never exceeds the 80-character text budget" {
    long=$(printf 'wordy%.0s ' $(seq 1 30))
    add_entry "$(now)" 5 30 "${long% }"
    run "$HISTORY" 1
    text=${output#*words) }
    [ "${#text}" -le 80 ]
}

# --- Retention: HISTORY_TEXT_DAYS and HISTORY -------------------------------

ago() {  # ago <days> — a timestamp that many days back
    python3 -c 'import datetime, sys
print((datetime.datetime.now() - datetime.timedelta(days=float(sys.argv[1]))).isoformat(timespec="seconds"))' "$1"
}

# lacks <pattern> <file> — "! grep" fails a test only on its last line
lacks() { if grep -qE -- "$1" "$2"; then return 1; fi; }

settings() { printf '%s\n' "$@" > "$SANDBOX/.env"; }

# field <line> <name> — one field of an entry, "-" when it is not there
field() {
    sed -n "${1}p" "$HIST_FILE" | python3 -c 'import json, sys
print(json.loads(sys.stdin.read()).get(sys.argv[1], "-"))' "$2"
}

mode_of() { python3 -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }

# append <text> — what bin/sayit does after a dictation of 2 s and 3 words
append() {
    printf '%s' "$1" | "$SANDBOX/bin/sayit-history-store" append 100.0 102.0 3 102.0 102.5 0
}

@test "without the settings nothing is ever removed" {
    add_entry "$(ago 4000)" 1 2 "very old"
    cp "$HIST_FILE" "$BATS_TEST_TMPDIR/before"
    run "$HISTORY"
    [[ "$output" == *"very old"* ]]
    run "$HISTORY" --prune
    [ "$status" -eq 0 ]
    [[ "$output" == *"all text is kept"* ]]
    cmp "$HIST_FILE" "$BATS_TEST_TMPDIR/before"
}

@test "HISTORY_TEXT_DAYS removes only the text, and only from older entries" {
    printf '{"time": "%s", "seconds": 4.5, "words": 9, "latency": 0.8, "app": "Mejl", "text": "gammal text åäö"}\n' \
        "$(ago 31)" >> "$HIST_FILE"
    add_entry "$(ago 29)" 2 3 "still here"
    settings 'HISTORY_TEXT_DAYS=30'
    run "$HISTORY" --prune
    [ "$status" -eq 0 ]
    [ "$output" = "Text removed from 1 entry" ]
    lacks "gammal text" "$HIST_FILE"
    [ "$(field 1 text)" = "-" ]
    [ "$(field 1 seconds)" = "4.5" ]
    [ "$(field 1 words)" = "9" ]
    [ "$(field 1 latency)" = "0.8" ]
    [ "$(field 1 app)" = "Mejl" ]
    [ "$(field 2 text)" = "still here" ]
}

@test "the statistics are the same before and after the text has gone" {
    add_entry "$(ago 40)" 60 80 "old"
    add_entry "$(ago 3)" 30 50 "new"
    run "$HISTORY" --stat
    before="$output"
    settings 'HISTORY=0'
    run "$HISTORY" --stat
    [ "$status" -eq 0 ]
    [ "$output" = "$before" ]
    lacks '"text"' "$HIST_FILE"
}

@test "the listing applies the setting first, and says when a text is not kept" {
    add_entry "$(ago 8)" 1 2 "expired words"
    add_entry "$(ago 6)" 1 2 "kept words"
    settings 'HISTORY_TEXT_DAYS="7"'
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == "  1 "*"(2 words) (text not kept)" ]]
    [[ "${lines[1]}" == "  2 "*"kept words" ]]
    lacks "expired words" "$HIST_FILE"
}

@test "line numbers stay put: --copy N gives the same entry after a pruning" {
    add_entry "$(ago 9)" 1 1 "one"
    printf '\n' >> "$HIST_FILE"
    echo '{"time": "cut off, te' >> "$HIST_FILE"
    add_entry "$(ago 8)" 1 1 "two"
    add_entry "$(now)" 1 1 "three"
    settings 'HISTORY_TEXT_DAYS=7'
    STUB="$BATS_TEST_TMPDIR/stub"
    mkdir -p "$STUB"
    printf '#!/usr/bin/env bash\ncat > "%s/clip"\n' "$STUB" > "$STUB/wl-copy"
    chmod +x "$STUB/wl-copy"
    PATH="$STUB:$PATH" run "$HISTORY" --copy 5
    [ "$status" -eq 0 ]
    [ "$(cat "$STUB/clip")" = "three" ]
    [ "$(wc -l < "$HIST_FILE")" -eq 5 ]
}

@test "a cut-off line can hold text, so it is emptied with the entry after it" {
    echo '{"time": "2020-01-01T10:00:00", "text": "half a secr' >> "$HIST_FILE"
    add_entry "$(ago 8)" 1 1 "old"
    echo '{"seconds": 1, "text": "undated' >> "$HIST_FILE"
    add_entry "$(now)" 1 1 "new"
    settings 'HISTORY_TEXT_DAYS=7'
    run "$HISTORY" --prune
    [ "$status" -eq 0 ]
    lacks "half a secr" "$HIST_FILE"
    # Written after the old entry and before the new one: not known to be old.
    grep -q "undated" "$HIST_FILE"
    [ "$(wc -l < "$HIST_FILE")" -eq 4 ]
}

@test "an entry without a readable time is as old as the one after it" {
    printf '{"seconds": 1, "words": 1, "text": "no time, old"}\n' >> "$HIST_FILE"
    add_entry "$(ago 8)" 1 1 "old"
    printf '{"time": "yesterday", "words": 1, "text": "no time, last"}\n' >> "$HIST_FILE"
    settings 'HISTORY_TEXT_DAYS=7'
    run "$HISTORY" --prune
    [ "$output" = "Text removed from 2 entries" ]
    [ "$(field 1 words)" = "1" ]
    [ "$(field 3 text)" = "no time, last" ]
}

@test "a value that is not a number of days removes nothing, and says so" {
    add_entry "$(ago 4000)" 1 2 "very old"
    for value in 0 -1 30d 1.5 soon; do
        settings "HISTORY_TEXT_DAYS=$value"
        run "$HISTORY"
        [ "$status" -eq 0 ]
        [[ "$output" == *"HISTORY_TEXT_DAYS=$value is not a number of days"* ]]
        [[ "$output" == *"very old"* ]]
        HISTORY_TEXT_DAYS=$value append "ny text"
        grep -q "very old" "$HIST_FILE"
    done
    settings 'HISTORY_TEXT_DAYS=999999999'
    run "$HISTORY"
    [ "$status" -eq 0 ]
    [[ "$output" == *"very old"* ]]
}

@test "HISTORY=0: a dictation is written without its text, and older text goes" {
    add_entry "$(now)" 1 2 "said before"
    HISTORY=0 append "hemlig text"
    lacks "hemlig" "$HIST_FILE"
    lacks '"text"' "$HIST_FILE"
    [ "$(wc -l < "$HIST_FILE")" -eq 2 ]
    [ "$(field 2 words)" = "3" ]
    [ "$(field 2 seconds)" = "2.0" ]
    [ "$(field 2 latency)" = "0.5" ]
}

@test "a dictation applies HISTORY_TEXT_DAYS to the ones before it" {
    add_entry "$(ago 2)" 1 2 "expired"
    HISTORY_TEXT_DAYS=1 append "fräsch text"
    lacks "expired" "$HIST_FILE"
    [ "$(field 2 text)" = "fräsch text" ]
}

@test "--inject last with no text kept fails, and never reaches back to an older one" {
    add_entry "$(now)" 1 1 "older"
    printf '{"time": "%s", "seconds": 1, "words": 2}\n' "$(now)" >> "$HIST_FILE"
    printf '#!/usr/bin/env bash\ntouch "%s/injected"\n' "$BATS_TEST_TMPDIR" > "$SANDBOX/bin/sayit-inject"
    run "$HISTORY" --inject last
    [ "$status" -eq 1 ]
    [[ "$output" == *"not kept"* ]]
    [[ "$output" != *"Corrupt"* ]]
    [ ! -e "$BATS_TEST_TMPDIR/injected" ]
}

@test "the history is its owner's alone, whoever writes it and however it was" {
    local others="history.jsonl history.jsonl.lock "
    umask 022
    "$HISTORY"                           # creates it
    [ "$(mode_of "$HIST_FILE")" = "0o600" ]
    rm "$HIST_FILE"
    append "text"                        # so does a dictation
    [ "$(mode_of "$HIST_FILE")" = "0o600" ]
    chmod 644 "$HIST_FILE"
    append "text"
    [ "$(mode_of "$HIST_FILE")" = "0o600" ]
    chmod 644 "$HIST_FILE"
    "$HISTORY"
    [ "$(mode_of "$HIST_FILE")" = "0o600" ]
    add_entry "$(ago 9)" 1 1 "old"
    settings 'HISTORY_TEXT_DAYS=7'
    "$HISTORY" --prune
    [ "$(mode_of "$HIST_FILE")" = "0o600" ]
    [ "$(ls -A "$(dirname "$HIST_FILE")" | sort | tr '\n' ' ')" = "$others" ]
}

@test "a copy left by a killed pruning is removed by the next writer" {
    add_entry "$(now)" 1 1 "text"
    echo 'left behind' > "$HIST_FILE.tmp"
    append "nästa"
    [ ! -e "$HIST_FILE.tmp" ]
}

@test "a history that is a symbolic link stays one" {
    mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
    add_entry "$(ago 9)" 1 1 "old"
    mv "$HIST_FILE" "$BATS_TEST_TMPDIR/elsewhere/h.jsonl"
    ln -s "$BATS_TEST_TMPDIR/elsewhere/h.jsonl" "$HIST_FILE"
    settings 'HISTORY=0'
    "$HISTORY" --prune
    [ -L "$HIST_FILE" ]
    lacks old "$BATS_TEST_TMPDIR/elsewhere/h.jsonl"
}

@test "a pruning that cannot write leaves the history whole and the dictation saved" {
    [ "$(id -u)" -ne 0 ] || skip "root writes anywhere"
    add_entry "$(ago 9)" 1 1 "old"
    append "makes the lock file"
    chmod 500 "$(dirname "$HIST_FILE")"
    HISTORY_TEXT_DAYS=7 run append "ny text"
    chmod 700 "$(dirname "$HIST_FILE")"
    [ "$status" -eq 0 ]
    [[ "$output" == *"old text not removed"* ]]
    grep -q '"old"' "$HIST_FILE"
    [ "$(field 3 text)" = "ny text" ]
}

@test "no dictation is lost to prunings and other dictations going on at once" {
    for i in $(seq 1 300); do add_entry "$(ago 9)" 1 1 "old $i"; done
    export HISTORY_TEXT_DAYS=7
    pids=()
    for w in 1 2 3 4; do
        ( for i in $(seq 1 15); do append "writer $w entry $i"; done ) &
        pids+=($!)
    done
    # Each round has something to remove, so each one replaces the file.
    ( for _ in $(seq 1 15); do
          printf '{"time": "2020-01-01T10:00:00", "seconds": 0, "words": 0, "text": "planted"}\n' \
              | python3 -c 'import fcntl, os, sys
lock = os.open(sys.argv[1] + ".lock", os.O_RDWR | os.O_CREAT, 0o600)
fcntl.flock(lock, fcntl.LOCK_EX)
with open(sys.argv[1], "a") as f: f.write(sys.stdin.read())' "$HIST_FILE"
          "$SANDBOX/bin/sayit-history-store" prune
      done ) &
    pids+=($!)
    for p in "${pids[@]}"; do wait "$p"; done
    [ "$(wc -l < "$HIST_FILE")" -eq 375 ]
    [ "$(grep -c '"writer [1-4] entry [0-9]*"' "$HIST_FILE")" -eq 60 ]
    lacks '"old|planted' "$HIST_FILE"
    python3 -c 'import json, sys
for line in open(sys.argv[1], encoding="utf-8"): json.loads(line)' "$HIST_FILE"
}

@test "--clear waits for a pruning, so a cleared history stays cleared" {
    add_entry "$(now)" 1 1 "text"
    append "makes the lock file"
    python3 -c 'import fcntl, os, sys, time
lock = os.open(sys.argv[1] + ".lock", os.O_RDWR)
fcntl.flock(lock, fcntl.LOCK_EX)
open(sys.argv[2], "w").close()
time.sleep(1)' "$HIST_FILE" "$BATS_TEST_TMPDIR/held" &
    holder=$!
    until [ -e "$BATS_TEST_TMPDIR/held" ]; do sleep 0.02; done
    "$HISTORY" --clear &
    clearing=$!
    sleep 0.4
    [ -s "$HIST_FILE" ]
    wait "$holder" "$clearing"
    [ ! -s "$HIST_FILE" ]
}
