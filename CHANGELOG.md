# Changelog

## 2026-12-26 (v1.1.0)

- Choose how long the text of a dictation is kept, on all three platforms.
  `HISTORY_TEXT_DAYS=30` removes the text from `history.jsonl` after 30 days,
  and `HISTORY=0` never writes it; time, length and word count stay, so the
  statistics do not change. Both apply to the dictations already there, and
  nothing changes until you set one. Every dictation and every
  `sayit-history` command applies them; `--prune` (`-Prune` on Windows) does
  only that. On macOS it is **Keep the text of dictations** under Settings >
  General, which asks before it removes anything. The doctors report it.
- The history has one writer, `bin/sayit-history-store` (`win\lib\history.ps1`
  on Windows), which locks the file: a dictation saved while old text is being
  removed is never lost.
- Linux and macOS: `history.jsonl` is readable by its owner only (mode 0600). A
  file an earlier version created wider is tightened at the next dictation or
  `sayit-history` command.
- macOS: the sound comes back up when a recording started with a tap never got
  going, or was ended from the terminal. With `MEDIA_WHILE_RECORDING` it stayed
  down, or paused, until the next dictation.
- A new social card (`docs/social-preview.png`): the wordmark in brushed
  metal with a red glow on IT, the overlay's pill with a voice wave, on a
  dark background. `docs/make-social-preview.py` now renders it as a page
  in a headless Chrome or Chromium instead of with pycairo and librsvg.
- macOS: a Settings window. **Settings…** (⌘,) in the menu shows every
  setting in six tabs (General, Dictation, Text, Apps, Appearance, Advanced)
  and writes each change to `.env` in place, keeping its comments; Sayit
  notices any change to `.env` within a couple of seconds, so **Open
  Settings…** and **Reload Settings** are gone. **Record…** sets the trigger
  by pressing it.
- macOS: a second trigger, `TRIGGER_BUTTON2` and `TRIGGER_LABEL2`: a mouse
  button and a key, say. Either starts a recording and the one that started
  it ends it.
- macOS: per-app settings. An app can have its own language, words to expect
  and spoken punctuation (Settings > Apps), kept in
  `~/.config/sayit/apps/<bundle id>.env`.
- macOS: `MEDIA_WHILE_RECORDING` turns all sound down to a tenth (`lower`,
  the output volume, so a video in a browser too) or pauses Music and Spotify
  (`pause`) while you dictate, and puts back what it changed.
- macOS: **Learn From Selection…** in the menu. Correct a dictation where it
  landed, select it, and Sayit proposes the replaced words as wordlist rules
  to tick.
- macOS: KB-Whisper models can be downloaded from Settings > Dictation,
  checked against the same sha256 as `install.sh`.
- macOS: the interface follows the system language: English, or Swedish.
- macOS: the Statistics window puts the year calendar across the window and
  the tiles in a row under it, adds the time from release to text and the
  apps you dictate in, and follows the text size, accent colour, theme and
  layout chosen under Settings > Appearance (⌘+ and ⌘− change the size).
  `history.jsonl` gains `latency` and `app` on macOS.
- The logo shows the pill as it looks while you speak: the voice wave.
- The README leads with macOS, with a new demo and pictures of the Mac app.

- The pill says **No sound from the mic** in red while you still hold the
  trigger, when the microphone has delivered nothing but digital silence for
  1.5 s: permission denied, input muted or the wrong device. A quiet room
  never sets it off; a working microphone is never exactly zero. Before, only
  the error log said so, after the release. Linux (overlay style), Windows
  and macOS, from one `SILENT_AFTER_S` that `docs/check-geometry.py` keeps
  equal on all three.
- Snippets: say a cue on its own, "min signatur" or "my address", and the
  text saved for it is pasted instead, line breaks included. One TSV line per
  snippet in `~/.config/sayit/snippets.tsv` (or `SNIPPETS` in `.env`), cue and
  text; `config/snippets.example.tsv` shows the format. The whole dictation
  must be the cue, ignoring case and the punctuation at its ends. Linux and
  macOS; new `bin/sayit-snippets`.
- macOS: a Statistics window. **Statistics and History…** in the menu bar item, or
  opening Sayit.app again while it runs, opens it on the top left quarter of
  the screen. It shows the words dictated today, in 7 days, 30 days or all
  time as one large number, the pace against typing (`TYPING_WPM`) and the
  time saved, words per hour, day or week as bars against a scale that
  follows the busiest period, a year of days as a calendar, the streak, peak
  hour, best day and words per dictation, and the history to search and copy
  from. It carries the README's lockup and red, on black glass (Liquid Glass
  from macOS 26), and puts the panel beside the charts when the window is
  wide. It reads `history.jsonl` and writes nothing. While it is open Sayit
  has a Dock icon; Cmd+Q and the Dock's Quit close the window, and the
  trigger keeps running.
- macOS: about 30 ms less between the release and the text, and the
  microphone opens about 20 ms sooner. `bin/sayit` no longer starts
  `sayit-bt` and `sayit-indicator` there (both were one-line no-ops costing a
  bash start each), looks for the stopped recorder every 5 ms at first
  instead of every 20, and `SAYIT_PROFILE=1` asks for the boot time once per
  dictation instead of at every mark.
- `SPOKEN_PUNCTUATION=1` turns spoken punctuation into marks: "frågetecken",
  "utropstecken", "kommatecken", "kolon" and "semikolon" attach to the word
  before them and replace the punctuation the model added, and "snedstreck"
  or "slash" joins the words on both sides, so "slash Users slash alex"
  becomes `/Users/alex`. A wordlist rule that maps a word to a bare mark is
  tidied the same way. Linux and macOS, off by default; new
  `bin/sayit-punctuation`.
- macOS: `install.sh` builds whisper.cpp v1.9.5; Linux and Windows stay on
  v1.9.2. On an Apple M6 it gave the same text as v1.9.2 on 450 FLEURS clips
  with sayit's settings, a little faster: 7 ms in the median, 7% at p95, 6-8%
  with the full window or beam 5. Run `./install.sh --rebuild` to upgrade.
- `tests/benchmark.sh` runs on macOS: it no longer stops at GNU `sed -i`, and
  its warm runs no longer turn into the cold CLI by reading the running
  daemon's private path. `BENCH_BEAM` and `BENCH_THREADS` set the test
  server's beam size and threads.
- docs: five engine changes measured on Apple Silicon - whisper.cpp v1.9.5,
  no temperature fallback, 6 threads, Silero VAD v6.2.0 and a longer Metal
  residency keep-alive. Only the first is taken: the others changed nothing,
  except the keep-alive, which saved about 0.1 s on the first dictation after
  a long pause at the cost of an hour of GPU heartbeats after every dictation.

- macOS: `SEGMENT_WHILE_RECORDING=1` transcribes while you speak. `sayit-rec`
  cuts the recording at pauses (0.4 s, pieces of at least 4 s) and a
  background worker sends each piece to the warm daemon with the previous
  piece's text as its prompt, so at release only the last piece is left.
  Short dictations, and any piece that fails, take the whole-recording path
  as before. Off by default; `sayit-transcribe` gains `--part` and `--join`,
  and `sayit-rec` gains `--replay` for tests and the new
  `tests/segment-benchmark.sh`.
- macOS: the daemon's private path moves from the per-user temporary
  directory, which macOS clears of files older than three days every night, to
  `~/.local/state/sayit/sayit-daemon.path` (`$XDG_STATE_HOME`). A server that
  ran for more than three days no longer sends every dictation to the slow
  cold CLI.
- macOS: `sayit-paste` answers as soon as `Cmd+V` is out and restores the
  previous clipboard on its own, so the status, the history and the busy
  marker no longer wait out `PASTE_RESTORE_DELAY` (about one second per
  dictation).
- macOS: Secure Input keeps the dictation on the clipboard only when the app
  in front turned it on. An app in the background that left it on no longer
  stops the clipboard restore, and the log and the doctor name the app.
- `install.sh` verifies a download by comparing its digest instead of piping
  a checklist to `sha256sum -c`, which Apple's `sha256sum` (macOS 27) rejects:
  the model download no longer fails with a false checksum mismatch there.
- macOS: Sayit.app has an icon - the pill, with its lit lamp and the voice
  wave it draws while you speak, on a dark tile. `mac/Sources/Icon` draws it
  from the pill's own geometry at install time, and `iconutil` packs it into
  the bundle.
- Linux: the clipboard paste names its type (UTF-8 text) and retries a
  transient `wl-copy` failure once; `wl-copy` keeps its payload in the private
  runtime directory instead of `/tmp`; and the keycode-typing fallback is used
  only for plain ASCII, so a failed paste can no longer type damaged Swedish
  letters.
- Linux: the meter stops its whole capture pipeline, microphone included, even
  when the release arrives between spawning the pipeline and recording its PID.

- Rework the README: the logo, highlights, a pipeline diagram, a platform
  overview and measured macOS performance come first, the installation steps
  stay short and link to the full guides.
- Replace the terminal-only demo with one dark, animated illustration of a
  dictation: a text field, the thumb button and the pill, through the meter
  and the paste. `docs/make-demo.swift` draws it with
  Sayit's own `PillView`, so it shows exactly what the app shows.
- Head the README with the SAYIT wordmark and tagline alone
  (`docs/logo-wordmark.svg`, written by `docs/build-logo.py`), without the pill.
  The social preview card shows the same wordmark.
- Add `docs/social-preview.png`, the repository's link card, and
  `docs/make-social-preview.py`, which renders it from the lockup.
- The recording pill draws a voice wave on every platform: 21 thin bars,
  tallest in the middle and tapering to the ends, each moving a little on its
  own while audio arrives, a row of dots at silence. Linux, Windows and macOS
  compute it from the same `VOICE_*` constants and formula, and
  `docs/check-geometry.py` holds the copies to the overlay's. The 26-bar meter
  it replaces is gone; the logo and the resident pill keep the mark.
- macOS: the menu bar icon shows an ellipsis while the transcription runs.
  The pill goes at release, as on the other platforms.
- macOS: Sayit's menu shows whether the transcription server answers, and adds
  **Paste Last Dictation**, **Open Settings…** and **Restart Transcription
  Server**. `TRIGGER_LABEL` names the trigger in the menu (say, the thumb
  button a vendor utility sends as button 5).
- `sayit-history --copy` and `--inject` take `last` for the newest entry, and
  `--inject` hands the text to `sayit-inject` on stdin.
- macOS: every outcome reaches the menu. A failed start keeps its reason (the
  missing device, the denied permission) instead of being replaced by "No
  recording in progress"; a paste without Accessibility or under Secure Input
  says the text is on the clipboard; a fallback to the cold CLI is announced;
  problems carry a level that turns the icon orange; old outcomes show their
  age.
- macOS: a recording whose recorder ended on its own (`MAX_RECORD_SECONDS`, a
  device that went away) is transcribed straight away, not at the next press.
- macOS: the daemon serves under a random path prefix, readable only by the
  user, so a web page cannot reach `whisper-server`'s `/load`.
- macOS: `mac/install.sh` signs with a local self-signed identity, so rebuilds
  keep the Microphone and Accessibility grants, and resets stale grants when
  the signature's requirement changes.
- macOS: Sayit checks Accessibility every 10 s instead of every second and
  polls once a second when idle, for fewer idle wakeups.
- The dictated text reaches `sayit-inject` on stdin, never in argv.
- Add `AUDIO_CTX_ADAPTIVE` (off by default): the daemon encodes a window sized
  to the clip, in multiples of 256 frames, with a full-window retry when a
  result looks wrong. About 0.3 s faster per dictation on Apple Silicon.
- Document how to give a Logitech button a real mouse-button action in Logi
  Options+; its Back, Forward and gesture presets never reach Sayit.

## 2026-10-28 (v1.0.0)

- Add macOS support. The bash scripts in `bin/` now run on macOS too, with
  Darwin branches for the run directory, process identity, profiling and
  status reporting. `install.sh` installs `cmake` and `bash` from Homebrew,
  builds whisper.cpp with Metal and downloads the large model on Apple Silicon,
  where the scripts prefer it.
- Add `Sayit.app`, a menu bar agent built with `swiftc`: a push-to-talk event
  tap with `auto`, `hold` and `toggle` modes, Escape to cancel and a trigger
  probe; the recording pill in its transient and resident forms; the last
  status in the menu instead of notifications. It runs `bin/sayit` like any
  other trigger.
- Add `sayit-rec` (AVCaptureSession capture with level publishing, a recording
  cap and a silent-capture report) and `sayit-paste` (clipboard and `Cmd+V`
  with the whole previous clipboard restored and nspasteboard.org markers, or
  Unicode typing).
- Add `mac/install.sh`, which builds, signs and installs the app and loads
  LaunchAgents for it and the warm daemon, and `mac/sayit-doctor`, the
  read-only macOS diagnostics behind `./bin/sayit doctor`.
- New settings: `TRIGGER_MODE`, `INDICATOR_RESIDENT` and
  `PASTE_RESTORE_DELAY`. `TRIGGER_BUTTON`, `TRIGGER_SUPPRESS`, `INJECT_METHOD`,
  `MAX_RECORD_SECONDS` and the `INDICATOR_*` settings now also apply on macOS.
- Document installation, configuration, troubleshooting, architecture and the
  security model for macOS.

## 2026-09-17

- Simplify the project overview, put platform setup first and clarify runtime
  resource use, installation requirements and text-injection limits.

- Keep capture compiled in the Windows trigger host, opening the microphone
  on a native thread per press. Signal the waveform only after capture starts,
  and stop capture immediately on release.
- Retain the CLI recording path and native transcription fallback.
- Keep transcription and text delivery loaded in a reusable STA worker. Queue
  completed recordings in order while the input hook continues pumping.
- Verify a full application restart through the existing Windows logon task:
  trigger and fast engine ready after 14.3 seconds, with no diagnostic failures.
  Dictation and automatic startup were also confirmed after a Windows reboot.

- Add optional OpenVINO/Turbo support on Windows with an isolated installer,
  verified model files, engine selection, health checks, rollback and logon
  startup. Keep the original native engine as a local fallback.
- Match the Windows recording indicator to the Linux transient waveform:
  26 bars, no lamp or wordmark, hidden between recordings without losing focus.
  Use a plain black background without an outline on Windows.
- Record a paired Windows HTTP benchmark: 3.906 s to 2.235 s mean across eight
  public Swedish clips; a small sample, not a general accuracy claim.

## 2026-09-15

- Add an optional Linux Whisper large-v3-turbo engine using OpenVINO on Intel
  graphics, with an isolated installer and a checksummed model manifest.
- Add persistent engine selection, startup health checks, dictation locking
  and restoration of the previous configuration if a switch fails.
- Document platform limits, configuration, privacy and a paired Swedish
  benchmark; add protocol, model integrity and service rollback tests.
- Refresh the Linux demo to show the transient waveform used during recording.
- Require the whisper.cpp source directory to be its own Git checkout during
  installation, so an enclosing home-directory repository cannot be mistaken
  for a valid source tree.

- Disable token timestamps on Linux daemon requests, matching the CLI fallback.
  This prevents the server's default line wrapping from splitting words and
  inserting spaces inside them during text normalization.

- Remove the red lamp and wordmark from Linux's transient recording pill.
  Let its voice meter span the available width, while retaining the window
  size and position. Resident and placement windows retain their microphone
  status lamp and wordmark.
