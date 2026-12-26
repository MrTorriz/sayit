[← README](../README.md) · [Install: Linux](INSTALL-LINUX.md) · [Windows](INSTALL-WINDOWS.md) · [macOS](INSTALL-MACOS.md) · **Configuration** · [Troubleshooting](TROUBLESHOOTING.md) · [Performance](PERFORMANCE.md) · [Architecture](ARCHITECTURE.md)

# Configuration

Everything lives in `.env`, created from [`.env.example`](../.env.example) by
whichever installer you ran. All three platforms read the same file; a setting
a platform does not use is ignored there.

On macOS, **Settings…** in Sayit's menu edits the same file: every change is
written to `.env` at once, keeping its comments, and the settings below can be
changed either way. An app can also have its own `SPEECH_LANGUAGE`,
`INITIAL_PROMPT` and `SPOKEN_PUNCTUATION` (Settings > Apps), kept in
`~/.config/sayit/apps/<bundle id>.env` and read after `.env` when that app is
in front as a recording starts.

- [Settings](#settings)
- [When a change takes effect](#when-a-change-takes-effect)
- [Environment overrides that are not in .env](#environment-overrides-that-are-not-in-env)
- [Accuracy: VAD, beam search, initial prompt, suppression](#accuracy-vad-beam-search-initial-prompt-suppression)
- [Choosing a model size](#choosing-a-model-size)
- [How long text is kept](#how-long-text-is-kept)
- [Custom wordlist](#custom-wordlist)
- [Spoken punctuation](#spoken-punctuation)
- [How .env is read](#how-env-is-read)

The base transcription tables below describe whisper.cpp. For the optional
engine on Linux or Windows, see [OpenVINO settings](OPENVINO.md#configuration): `OPENVINO_HOME`,
`OPENVINO_DEVICE` and `WHISPER_LIB`. It shares `DAEMON_PORT`, `SPEECH_LANGUAGE`,
`INITIAL_PROMPT`, `VAD_MODEL`, `VAD_THRESHOLD` and the client wordlist. GGML model
selection, `BEAM`, `THREADS` and `SUPPRESS_REGEX` affect the native engine and
CLI fallback; they do not change OpenVINO inference. The other VAD settings
control whisper.cpp segment cutting and are unused by the OpenVINO speech gate.

## Settings

The Default column is the value the code falls back to when the setting is
absent or empty — not the literal text in `.env.example`, which leaves several
of them empty on purpose so the code can resolve a repo-relative path.

| Variable | Default | Platform | Purpose |
| --- | --- | --- | --- |
| `MODEL_PATH` | `models/ggml-kb-whisper-medium-q5_0.bin`; on an Apple Silicon Mac `models/ggml-kb-whisper-large-q5_0.bin` when that file exists | all | GGML model file. Empty resolves to the repo default |
| `WHISPER_CLI` | Linux path in the template | all | `whisper-cli` binary. The template's path is also where `install.sh` links it on macOS. `win\install.ps1` rewrites it to the build it produced when it creates `.env` |
| `WHISPER_SERVER` | Linux path in the template | all | `whisper-server` binary. Correct on macOS as it stands; same Windows rewrite as above |
| `SPEECH_LANGUAGE` | `sv` | all | ISO 639-1 language code passed to whisper |
| `AUDIO_SOURCE` | empty | all | Recording device. Linux: a PipeWire node name; empty means the headset mic, else the PipeWire default. Windows: the MMDevice endpoint ID when the driver reports one, otherwise the device name; empty means the Windows default capture device. macOS: a device UID or name, or part of a name — a PipeWire node name that embeds the device name also matches; empty means the system default input |
| `THREADS` | `8` on Linux and macOS, `6` on Windows | all | CPU threads for whisper.cpp, passed to both the daemon at start and the CLI fallback. The platforms genuinely differ in default |
| `BEAM` | `5` | all | Beam search size; `-1` is greedy |
| `AUDIO_CTX_ADAPTIVE` | `0` | Linux, macOS | `1` = encode a window sized to the clip instead of the full 30 s (daemon only), with a full-window retry when the result looks wrong |
| `VAD_MODEL` | `models/ggml-silero-v5.1.2.bin` | all | Silero VAD. Point it at a missing file to disable VAD |
| `VAD_SPEECH_PAD_MS` | `250` | all | Audio kept after the detected end of speech, in ms. The only one of the four that lengthens the tail |
| `VAD_THRESHOLD` | `0.30` | all | Speech probability above which Silero calls a 32 ms frame speech. whisper.cpp's own default is `0.5` |
| `VAD_MIN_SPEECH_MS` | `0` | all | Segments shorter than this are discarded. `0` discards nothing |
| `VAD_MIN_SILENCE_MS` | `300` | all | Silence needed before a segment is closed. Does **not** lengthen the tail, however high it is set |
| `INITIAL_PROMPT` | empty | all | One short natural sentence of context, not a term list. See [Accuracy](#accuracy-vad-beam-search-initial-prompt-suppression) |
| `SUPPRESS_REGEX` | empty | all | Regex for stubborn hallucinated phrases. Never passed to `whisper-server` on Windows, which has no such option |
| `DAEMON_PORT` | `9876` | all | Port for the warm whisper-server, on `127.0.0.1` |
| `TYPING_WPM` | `40` | all | Assumed typing speed for the time-saved statistic |
| `HISTORY_TEXT_DAYS` | (empty) | all | Days the text of a dictation is kept in the history, a whole number from 1. The numbers stay. Empty keeps the text until you clear the history. See [How long text is kept](#how-long-text-is-kept) |
| `HISTORY` | `1` | all | `0` keeps no text, only the numbers, and **removes the text already in the history** |
| `WORDLIST` | platform default | all | Replacement wordlist. `~/.config/sayit/wordlist.tsv` on Linux and macOS, `%APPDATA%\sayit\wordlist.tsv` on Windows |
| `SPOKEN_PUNCTUATION` | `0` | Linux, macOS | `1` turns spoken punctuation such as "frågetecken" and "slash" into marks. See [Spoken punctuation](#spoken-punctuation) |
| `SNIPPETS` | `~/.config/sayit/snippets.tsv` | Linux, macOS | Spoken shortcuts: a dictation that is a cue becomes its saved text. No file, no snippets. See [Snippets](#snippets) |
| `RECORDING_INDICATOR` | `1` | all | Linux: the persistent notification. Windows and macOS: the on-screen pill. `0` turns it off |
| `LLM_CLEANUP` | `0` | Linux, macOS | `1` runs an LLM cleanup pass after transcription. **It sends the transcribed text to `LLM_URL`** |
| `LLM_URL` | `http://127.0.0.1:11434/api/generate` | Linux, macOS | Endpoint for that pass. Loopback keeps the text on the machine; any other host does not |
| `LLM_MODEL` | `gemma2:2b` | Linux, macOS | Model name passed to that endpoint |
| `RECORDING_METER` | `1` | Linux | Live microphone meter; `0` turns it off |
| `RECORDING_METER_STYLE` | `overlay` | Linux | `overlay` is sayit's own pill, `mark` the animated mark in the Plasma OSD, `wave` a waveform in the same OSD |
| `TRIGGER_BUTTON` | `XBUTTON2` on Windows; `F18` on macOS | Windows, macOS | Push-to-talk button. Windows: `XBUTTON1`, `XBUTTON2`, `MIDDLE`, or `VK` plus a virtual-key code such as `VK124` for F13. macOS: all of those, plus `F1`-`F20`, `MOUSE<n>` and `KEY<code>` as the probe prints them, named keys, a modifier key on its own such as `RIGHTOPTION`, and combinations such as `CTRL+OPTION+F12` — the full list is in [Installing on macOS](INSTALL-MACOS.md#choosing-the-trigger). Note that the template sets `XBUTTON2`, so a Mac reads mouse button 5 until you change it; `F18` applies only when the setting is empty or absent |
| `TRIGGER_SUPPRESS` | `1` | Windows, macOS | Swallow the trigger so the focused application never sees it; `0` lets it through. On macOS a modifier key used alone as the trigger is never swallowed |
| `TRIGGER_LABEL` | (empty) | macOS | The trigger's name in Sayit's menu, for when the system sees something other than what is under your thumb: `the thumb button` for a mouse button a vendor utility sends as button 5. Empty = the button's own name |
| `TRIGGER_MODE` | `auto` | macOS | `auto`: held 0.4 s or longer, release stops; a shorter tap latches and the next press stops. `hold`: release always stops. `toggle`: each press starts or stops. Escape cancels in every mode |
| `TRIGGER_BUTTON2` | (empty) | macOS | A second trigger that does the same as `TRIGGER_BUTTON`, with the same names: a key on the keyboard beside a mouse button, say. Either starts a recording and the one that started it ends it; `TRIGGER_MODE` and `TRIGGER_SUPPRESS` apply to both. Empty means none |
| `TRIGGER_LABEL2` | (empty) | macOS | The second trigger's name in Sayit's menu, as `TRIGGER_LABEL` |
| `MEDIA_WHILE_RECORDING` | (empty) | macOS | `lower` turns all sound down to a tenth while recording: the output volume, so a video in a browser goes down as much as music (on an output without a volume, such as a display over HDMI, Music and Spotify instead). `pause` pauses Music and Spotify if they were playing; macOS asks once for permission (Privacy & Security > Automation). Afterwards Sayit puts back what it changed, but not a volume you changed meanwhile. Empty or `off` leaves the sound alone |
| `INJECT_METHOD` | `auto` | Windows, macOS | Windows: `auto` types short text and pastes longer text; `type` always types; `clipboard` always pastes. macOS: `auto` and `clipboard` both paste with `Cmd+V` and restore the previous clipboard; `type` sends Unicode key events and never touches the clipboard |
| `INJECT_CLIPBOARD_THRESHOLD` | `100` | Windows | Length in characters above which `auto` switches from typing to pasting |
| `PASTE_RESTORE_DELAY` | `1.0` | macOS | Seconds between the paste and putting the previous clipboard back. Needs a decimal point |
| `MAX_RECORD_SECONDS` | `120` | Windows, macOS | Hard cap on a single recording. On macOS `sayit-rec` enforces it, and `0` disables the cap |
| `INDICATOR_SCALE` | `1.0` | Windows, macOS | Starting size of the on-screen pill; `1.0` is 160x40 px on Windows and 160x40 points on macOS. Values outside `0.5`-`4.0` fall back to `1.0`. On Windows a size dragged out on screen is saved and takes precedence over this; a Mac pill cannot be resized by dragging |
| `INDICATOR_LOCKED` | `0` | Windows, macOS | Windows: `0` lets you drag the pill to move it and drag either end to resize it, saving where you leave it; the pill then catches clicks on its own area. `1` makes it click-through and immovable, placeable only with `.\win\sayit-indicator.ps1 place`. macOS: the same choice for the resident pill only (moving, not resizing); the transient pill is always click-through, and **Place Indicator** in Sayit's menu works either way. It never takes focus on either |
| `INDICATOR_EXCLUDE_FROM_CAPTURE` | `1` | Windows, macOS | Keep the pill out of screen captures and screen shares. Needs Windows 10 2004 or later; older builds capture it anyway. On recent macOS it is best effort: a capture may show the pill regardless |
| `INDICATOR_RESIDENT` | `0` | macOS | `1` keeps the pill on screen for the whole session, with the lamp, meter and wordmark, the lamp lit while audio arrives. `0` shows it only while recording |
| `SEGMENT_WHILE_RECORDING` | `0` | macOS | `1` transcribes a long dictation piece by piece while you speak, so only the last piece is left at release. See [Transcribing while you speak](#transcribing-while-you-speak-macos) |

The settings above the Windows section in `.env.example` were the Linux ones.
`LLM_CLEANUP`, `LLM_URL`, `LLM_MODEL`, `SPOKEN_PUNCTUATION`, `SNIPPETS`,
`RECORDING_METER` and `RECORDING_METER_STYLE` sit there because they were
there first or belong to the shared transcriber, not because Windows reads
them: no file under `win\` does. macOS runs the Linux transcriber, so it
reads the three `LLM_*` settings, `SPOKEN_PUNCTUATION` and `SNIPPETS`, but not
the two meter
settings — `Sayit.app` draws its own pill. Conversely, macOS reads several
settings from the Windows section, deliberately under the same names, and adds
its own in a section at the end of the file.

## When a change takes effect

| Setting | Effect |
| --- | --- |
| `SPEECH_LANGUAGE`, `INITIAL_PROMPT`, the four `VAD_*` tuning settings, `AUDIO_CTX_ADAPTIVE` | Next dictation. They are sent with each request |
| macOS: `SEGMENT_WHILE_RECORDING` | Next dictation. Read when the recording starts |
| `THREADS`, `BEAM`, `VAD_MODEL` | Immediately for the CLI fallback, but fixed at server start for the daemon — restart it |
| `MODEL_PATH`, `DAEMON_PORT` | Immediately for the CLI fallback and for which port the client dials, but fixed at server start for the daemon — restart it |
| `WHISPER_SERVER` | Restart the daemon |
| macOS: `TRIGGER_BUTTON`, `TRIGGER_BUTTON2`, `TRIGGER_LABEL`, `TRIGGER_LABEL2`, `TRIGGER_SUPPRESS`, `TRIGGER_MODE`, `MEDIA_WHILE_RECORDING`, `RECORDING_INDICATOR`, `INDICATOR_RESIDENT`, `INDICATOR_LOCKED`, `INDICATOR_SCALE`, `INDICATOR_EXCLUDE_FROM_CAPTURE` | Within a couple of seconds: `Sayit.app` reads them, and notices when `.env` changes, whether its Settings window or a text editor changed it |
| `HISTORY_TEXT_DAYS`, `HISTORY` | Next dictation or `sayit-history` command, which also removes the text that is past its time. At once when changed in the Settings window on macOS |
| Everything else | Next invocation of the command that reads it |

Restarting the daemon:

```bash
systemctl --user restart sayit-daemon.service                          # Linux
launchctl kickstart -k gui/$(id -u)/io.github.mrtorriz.sayit.daemon    # macOS
```

```powershell
.\win\sayit-daemon.ps1 stop; .\win\sayit-daemon.ps1 start
```

`SUPPRESS_REGEX` is the one setting whose handling differs per platform. On
Linux and macOS, which share the transcriber, it always applies to the CLI
fallback, and it is forwarded to the daemon
only when the installed `whisper-server` build supports the flag. On Windows
it is never passed to the server at all — that binary has no
`--suppress-regex` option, and answers an unknown option by printing its usage
and exiting with status 0, so passing one made the warm daemon quit at startup
while looking like a clean shutdown. It is applied to the text of whichever
path served the dictation instead.

## Environment overrides that are not in .env

These are read from the environment, never from `.env`. They exist for
development and diagnostics.

| Variable | Read by | Effect |
| --- | --- | --- |
| `SAYIT_MODEL` | `bin/sayit-daemon`, `bin/sayit-transcribe` | Overrides `MODEL_PATH` for one invocation. For the daemon on Linux: `systemctl --user set-environment SAYIT_MODEL=...`. On macOS the daemon's environment is fixed in its LaunchAgent; use `MODEL_PATH` there |
| `SAYIT_PROFILE` | every platform | `1` writes per-stage timings to `sayit-profile.csv` in the run directory. Run id, timestamps and stage names only — never dictated text |
| `SAYIT_PROFILE_RUN` | every platform | Run id written into that CSV |
| `YDOTOOL_SOCKET` | `bin/sayit-inject` | Path to the ydotool socket. Defaults to `/run/.ydotool_socket`. Linux only |
| `WHISPER_REF` | `install.sh` | Tag or commit to build instead of the pinned release |
| `SAYIT_KEEP_CONSOLE` | `win\sayit-autostart.ps1` | `1` keeps the supervisor's console window visible |
| `SAYIT_SIGN_IDENTITY` | `mac/install.sh` | A code-signing identity in your keychain to sign `Sayit.app` with, instead of ad hoc. A stable identity lets upgrades keep the Microphone and Accessibility grants. Part of the build hash: set it on every run |
| `SAYIT_APP_DIR` | `mac/install.sh`, `mac/sayit-doctor` | Directory to install `Sayit.app` into instead of `/Applications` (or `~/Applications` when `/Applications` is not writable). The doctor looks there first when it is set, then in `~/Applications` and `/Applications`; set it for the doctor too |
| `XDG_RUNTIME_DIR` | every macOS component | When set, used as the run directory instead of the per-user temporary directory |
| `XDG_STATE_HOME` | `bin/sayit-daemon`, `bin/sayit-transcribe`, `Sayit.app`, `mac/sayit-doctor` | macOS: where the daemon's private path is kept, `$XDG_STATE_HOME/sayit/sayit-daemon.path`. Defaults to `~/.local/state`; the daemon and its readers must see the same value |
| `SAYIT_REPO` | `Sayit.app` | The repository whose `bin/sayit` to run. Set by the agent's LaunchAgent; the path recorded in the app at build time otherwise |
| `SAYIT_MAC_HELPERS` | `bin/sayit-record`, `bin/sayit-inject` | Directory holding `sayit-rec` and `sayit-paste`. Set by `Sayit.app` to its own bundle, so its grants apply |
| `SAYIT_DAEMON_LOG` | `bin/sayit-daemon` | Append the script's own errors and the server's output to this file; at each start a file past 1 MiB is moved to `.1` first. Set by the daemon's LaunchAgent to `~/Library/Logs/sayit/daemon.log` |
| `BENCH_MODEL`, `BENCH_VAD`, `BENCH_PORT`, `BENCH_DIR`, `BENCH_REPS`, `BENCH_STALL` | `tests/benchmark.sh` | See [Performance](PERFORMANCE.md#reproducing-the-linux-numbers) |

## Accuracy: VAD, beam search, initial prompt, suppression

Several settings raise quality, and all of them are on by default.

**VAD (`VAD_MODEL`)** — Silero Voice Activity Detection filters out non-speech
before the model sees the audio. Whisper hallucinates on silence — ghost text,
repeated phrases — and VAD removes that risk at the edges of every recording.

Four further settings decide where it cuts, and only one of them does what
people expect. `VAD_SPEECH_PAD_MS` is the only setting that lengthens the tail
of a phrase: whisper.cpp ends a segment at the first 32 ms frame whose speech
probability falls below `VAD_THRESHOLD` minus 0.15, and adds back only that
padding. Swedish unvoiced finals (-t, -s, -st, -rt) run 80-150 ms and score
low, which is why whisper.cpp's own default of 30 clips them off.
`VAD_MIN_SILENCE_MS` does not extend the tail however high it is set.
`VAD_MIN_SPEECH_MS` is a correctness setting rather than a quality one:
anything shorter is discarded, and when every segment is discarded the
transcription still succeeds — with an empty result and no error, so a
one-word answer can vanish without a trace. That is why sayit defaults it to
`0` where whisper.cpp defaults to 250.

**Beam search (`BEAM`)** — `5` decodes more accurately than greedy (`-1`).
On the Mac mini reference machine (FLEURS sv, 423 real clips) greedy was
0.15 s faster per dictation for 0.2 percentage points more word errors
(median 0.92 -> 0.77 s, WER 5.38 -> 5.60 %).

**Adaptive encoder window (`AUDIO_CTX_ADAPTIVE`)** — whisper always encodes a
30 s window, however short the dictation. `1` sizes it to the clip: the next
multiple of 256 frames above 1.15 x the length plus one second, at least 512
(10 s of audio), and the full window from 21.4 s up. On the same machine and
set that cut the median from 0.77 to 0.49 s, and short dictations from 0.50 to
0.21 s, for WER 5.60 -> 5.73 %, with no garbled result in 841 real clips. Only
multiples of 256 are ever sent: whisper.cpp's flash attention pads the
cross-attention cache to 256 and reads the padding unmasked, so any other size
picks up what an earlier request left there. As a guard, a result that is
empty, faster than five words a second, repeats a phrase three times or
compresses unusually well, or that took longer than 2.5 s, is transcribed
again with the full window. It applies to the warm daemon only, per request,
with no restart.

**Suppress non-speech** — the daemon and the CLI always suppress non-speech
tokens (`[music]`, brackets, noise). An optional `SUPPRESS_REGEX` additionally
removes specific recurring junk strings; see the note above for how it is
applied per platform. On Windows a regex that does not compile is recorded as
an error and ignored, so it never costs you the dictation. On Linux the value
is handed to `whisper-cli` and `whisper-server` unvalidated, and how a bad
pattern fails is up to them.

**Initial prompt (`INITIAL_PROMPT`)** — empty by default, and a term list is
the wrong thing to put in it. Whisper treats the slot as the transcript of the
preceding segment, not as a vocabulary. Measured across 11 datasets,
biasing-word prompts cut rare-word errors from 23.7% to 18.0% but made overall
word error rate **worse** on 6 of the 11, and worse still as the list grew
from 35 to 70 to 150 words ([arXiv:2502.11572](https://arxiv.org/abs/2502.11572)).
A dictation is a handful of words, so a long prompt leaves the decoder holding
far more prior text than audio — the regime where the model is reported to
emit the prompt itself as the transcript.

If you use it, use one short natural sentence in your dictation language,
around 25 tokens, carrying a few domain nouns in context, and leave rare-term
correction to the wordlist, which is deterministic. Two hard limits from
whisper.cpp: the prompt is truncated to 224 tokens (`n_text_ctx / 2`) from the
tail, and a `max_context` of 0 disables the initial prompt entirely — the two
sit behind the same guard.

**Flash attention** — always on; it speeds up inference on GPU.

**LLM cleanup (`LLM_CLEANUP=1`, Linux and macOS)** — fixes spelling, split words and
obvious errors with context. It POSTs the transcribed text to `LLM_URL`, which
defaults to a local Ollama; that is the only configuration in which the text
stays on your machine. Worth the latency only with a GPU-accelerated Ollama:
on CPU it is too slow (~15 s) and a small model can make technical terms
worse, so it is off by default. See [SECURITY.md](../SECURITY.md) before
pointing `LLM_URL` anywhere else.

## Transcribing while you speak (macOS)

Without it, the time from release to text grows with the length of the
dictation: the whole recording is transcribed after the release.
`SEGMENT_WHILE_RECORDING=1` has `sayit-rec` cut the recording at pauses while
it goes on, and each piece is transcribed at once by the warm daemon, so at
release only the last piece is left.

- **Where it cuts.** A pause is 0.4 s below a level that follows the
  recording's own: up to 10 dB above its quietest 5%, and only once speech
  stands at least 15 dB above that. A piece is at least 4 s long; past 12 s a
  0.24 s pause will do. Nothing is cut inside speech, so a dictation without a
  pause, and any dictation under 4 s, is transcribed whole after the release,
  exactly as with `0`.
- **How the pieces fit together.** Each piece is sent with `INITIAL_PROMPT`
  followed by the end of the previous piece's text as its prompt, so the
  decoder carries on where the last piece stopped. The texts are joined before
  the LLM cleanup and the wordlist, so a wordlist rule can match across a cut.
- **When something goes wrong.** A piece has no cold fallback. If one fails
  (the daemon is not answering), the whole recording goes down the usual path,
  CLI fallback included. A cancelled recording has its pieces dropped.
- **What it costs.** The pieces keep the GPU busy in bursts while you speak,
  and need the warm daemon to be of any use.

The measured effect is in
[Performance](PERFORMANCE.md#transcribing-while-you-speak).

## Choosing a model size

WER (lower is better) from
[KBLab's benchmarks](https://huggingface.co/KBLab/kb-whisper-medium) for
Swedish, compared with OpenAI whisper-large-v3:

| Size | File (q5_0) | RAM | Speed | WER (FLEURS / CommonVoice / NST) |
| --- | --- | --- | --- | --- |
| `kb-whisper-small` | 175 MB | low | fastest | 7.3 / 6.4 / 6.6 |
| `kb-whisper-medium` (default, except on Apple Silicon) | 539 MB | medium | fast | 6.6 / 5.4 / 5.8 |
| `kb-whisper-large` (default on Apple Silicon) | 1.1 GB | high | slower | **5.4 / 4.1 / 5.2** |
| OpenAI whisper-large-v3 | — | high | slower | 7.8 / 9.5 / 11.3 |

`large` makes roughly 10-24% fewer errors than `medium` depending on the test
set, mean around 18%. What it costs in latency has been measured on one
machine only, the [macOS reference machine](PERFORMANCE.md#macos-reference-machine),
where it was slower than medium but still answered a dictation of ordinary
length in about a second — which is why an Apple Silicon Mac downloads `large`
and the scripts prefer it there whenever the file is present.

On Linux and Windows it **has not been measured**, and by architecture it
should be a real cost rather than a rounding error: `large` runs 32 layers at
1280 state against `medium`'s 24 at 1024, roughly 2.1x the encoder compute,
and an integrated GPU sharing system memory is bandwidth bound, which lands
near the same ratio. Treat that figure as arithmetic, not as a benchmark, and
time it on your own machine before switching.

Switching, on Linux:

```bash
./install.sh --model large     # or small
# point MODEL_PATH in .env at the new file, then:
systemctl --user restart sayit-daemon.service
```

On macOS the same, with the daemon restarted through launchd. A size other
than the platform's default (large on Apple Silicon) is written to `MODEL_PATH`
in a new `.env`, or printed as the line to add to an existing one; without it
the scripts would keep preferring large whenever it is in `models/`:

```bash
./install.sh --model medium    # or small
# set MODEL_PATH as printed if your .env already existed, then:
launchctl kickstart -k gui/$(id -u)/io.github.mrtorriz.sayit.daemon
```

On Windows, put the model file in `models\` yourself, point `MODEL_PATH` at it
and restart the daemon.

For languages other than Swedish, download any GGML Whisper model — for
example from [ggml-org](https://huggingface.co/ggerganov/whisper.cpp) — then
set `MODEL_PATH` and `SPEECH_LANGUAGE`.

## How long text is kept

Every dictation adds a line to `history.jsonl`: when, how long, how many words
and what you said; on macOS also the app it went to and how long the text took
to arrive. By default all of it stays until you clear the history. Two
settings shorten that for the text and leave the numbers, so the statistics
are the same with and without it:

```bash
# The text goes after 30 days
HISTORY_TEXT_DAYS=30

# No text is kept at all
HISTORY=0
```

- **When.** Every dictation, and every `sayit-history` command, removes the
  text that is past its time. On macOS so does `Sayit.app` when it starts and
  at midnight. On Linux and Windows nothing runs in between, so a computer you
  do not dictate on keeps its old text until you do. `sayit-history --prune`
  (`-Prune` on Windows) does only that, for a timer or a scheduled task.
- **It cannot be undone.** `HISTORY=0`, or a lower number of days, applies to
  the dictations you already have. The Settings window on macOS asks first; an
  edit of `.env` does not. A value that is not a whole number from 1 (`0`,
  `30d`, `1.5`) removes nothing, and `sayit-history` and the doctor say so.
- **What stays.** The entry, with its line number, so `--copy 175` means the
  same dictation afterwards. The listing shows `(text not kept)` in place of
  the text. A line that is not a whole entry, from a crash mid-write, is
  emptied once the entry after it is past its time.
- **What stops working without the text.** Copying and re-injecting that
  entry. With `HISTORY=0` that is all of them: **Paste Last Dictation**
  (`--inject last`) and **Learn From Selection** on macOS have nothing to work
  with.
- **A dictation that could not be delivered** is normally still in the
  history. With `HISTORY=0` it is not. Linux and Windows then try to leave it
  on the clipboard; the notification on Linux, and `sayit-last-error.log` on
  Windows, say whether that worked. macOS already leaves the text on the
  clipboard when the paste is blocked; if `sayit-paste` itself fails, the
  dictation is lost.

The text leaves the file, not every trace of it: a backup or a snapshot made
earlier still has the old one, and freed disk blocks are not overwritten.

## Custom wordlist

Fix recurring mistranscriptions with a TSV of replacements. The file, the
format and the matching rules are identical on every platform; only the path
differs (`~/.config/sayit/wordlist.tsv` on Linux and macOS,
`%APPDATA%\sayit\wordlist.tsv` on Windows, or `WORDLIST` in `.env`).

```text
get hub	GitHub
docker komposse	docker-compose
```

Format is `original<TAB>replacement`. The rules:

- Applied after transcription, case-insensitively, on word boundaries.
- Longer originals are tried first, so a multi-word rule wins over a substring
  regardless of line order.
- Applied sequentially, so a replacement can itself be matched by a later,
  shorter rule.
- Originals are literal strings, never regexes.
- Lines starting with `#` are comments; blank lines are ignored.

Faster than editing the file: teach sayit directly from a mistake. The list is
deduplicated as it grows.

```bash
./bin/sayit-learn "gitting nore" "gitignore"   # add
./bin/sayit-learn --list                       # show all
./bin/sayit-learn --undo "gitting nore"        # remove
```

```powershell
.\win\sayit-learn.ps1 "gitting nore" "gitignore"
.\win\sayit-learn.ps1 -List
.\win\sayit-learn.ps1 -Undo "gitting nore"
```

## Spoken punctuation

With `SPOKEN_PUNCTUATION=1` (Linux and macOS) you can say the punctuation
instead of hoping the model guesses it. It runs after the wordlist, on the
whole dictation.

| Say | Get | Placed |
|---|---|---|
| frågetecken | `?` | straight after the previous word |
| utropstecken | `!` | straight after the previous word |
| kommatecken | `,` | straight after the previous word |
| kolon | `:` | straight after the previous word |
| semikolon | `;` | straight after the previous word |
| snedstreck, slash | `/` | joining the words on both sides |

```text
Hur går det, frågetecken.      ->  Hur går det?
slash Users slash alex         ->  /Users/alex
Slash commit.                  ->  /commit
Klart. Slash help              ->  Klart. /help
```

- The punctuation the model put around a spoken word goes with it, so the
  `?` replaces the period it would otherwise have written as well.
- A dictation that starts with a spoken slash is taken as a command and loses
  its final period.
- Words match case-insensitively and whole: "kolonin" and "frågetecknet" are
  left alone.
- Marks the model writes itself, URLs, decimals and times are never touched.
- Only words that are rare in ordinary speech are listed. "punkt" and "komma"
  are not ("en viktig punkt", "komma hem"), and neither is a spoken new line,
  since sayit pastes one line and a newline would press Enter in a terminal.

To add a word of your own, map it to the bare mark in the wordlist, for
example `utrop<TAB>!`. The mark then stands alone between spaces, and spoken
punctuation attaches it like the built-in words.

Off by default, because it changes words you may mean literally. Windows
does not read the setting.

## Snippets

Text you would otherwise type again and again, a signature, an address, a
template, can be saved under a spoken cue (Linux and macOS). Say the cue on
its own and the saved text is pasted instead of the words.

Create `~/.config/sayit/snippets.tsv`, or point `SNIPPETS` in `.env` at
another file. `config/snippets.example.tsv` has examples to start from. One
snippet per line, the cue and the text separated by a TAB; `\n` in the text is
a line break, `\t` a tab and `\\` a backslash:

```text
min signatur	Med vänliga hälsningar\nAlex
my address	Example Street 1\n123 45 Exampletown
```

- The whole dictation must be the cue. "Min signatur." matches, "lägg till
  min signatur" does not: a phrase inside running text is the wordlist's job.
- Case, the punctuation at either end and extra spaces are ignored, so the
  model's capital letter and final period do not stop a match.
- Snippets run last, after the wordlist and spoken punctuation, so a cue is
  matched against the text that would otherwise have been pasted.
- The first line with a matching cue wins. Without the file nothing changes.
- A line break is pasted as a line break. In a terminal without bracketed
  paste that runs the line, so keep multi-line snippets for editors, mail and
  chat. With `INJECT_METHOD=type` on macOS it is typed as Return.

Windows does not read the setting.

## How .env is read

The platforms read the same file differently, and the difference matters.

On Linux, `.env` is sourced as shell. `$HOME` and other shell syntax expand,
and a value there runs as code — including when `bin/sayit-doctor` reads it.

On Windows, `.env` is parsed as plain `KEY=VALUE` data and never executed, so
a value there cannot run as code. `%VAR%` is expanded in values; `$HOME` is
not.

On macOS it is read both ways. The bash scripts source it exactly as on Linux,
the doctor included. `Sayit.app` reads its own settings — the trigger and the
indicator — as plain data: quotes are stripped, an `export ` prefix and a
trailing ` # comment` on an unquoted value are ignored, `$HOME` and `${HOME}`
are expanded and nothing else is, and a later assignment wins over an earlier
one, as it does when bash sources the file. A value that only works through
shell evaluation therefore reaches the scripts but not the app.

Adding a setting takes all three: a default in `.env.example`, a row in the
table above, and the code that reads it. See
[CONTRIBUTING.md](../CONTRIBUTING.md).
