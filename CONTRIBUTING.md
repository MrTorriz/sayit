# Contributing

Thanks for your interest in improving sayit. Bug reports, fixes and focused
features are all welcome.

sayit is one repository for three platforms. `bin/` is Linux and macOS (bash,
plus the Python overlay on Linux); `mac/` holds the macOS additions (Swift,
plus its installer and doctor); `win/` is Windows (PowerShell 5.1, plus small
C# helpers). Linux and Windows both use the optional server in
`engines/openvino/`: check both when changing that shared server or its
protocol. A change in `bin/` can affect both Linux and macOS. Knowing which
platform a change touches decides what you have to run.

## Which platform does your change belong to?

| You touched | Platform | CI jobs that judge it |
| --- | --- | --- |
| `bin/`, `install*.sh`, `tests/`, `docs/*.py` | Linux, and macOS for `bin/`, `install.sh` and `tests/mac.bats` | `lint` and `test`, plus the macOS job |
| `mac/` (Swift sources, `install.sh`, `sayit-doctor`, tests) | macOS | the macOS job |
| `engines/openvino/` | Linux and Windows | `lint`, `openvino-protocol` and `windows`; inference also needs hardware checks |
| `win/` (`.ps1`, `lib/*.cs`, `tests/`) | Windows | `windows` |
| `README.md`, `docs/*.md` | Documentation | Review content and links |
| `.github/workflows/` | Both | Check every affected job |
| `.env.example` plus the code that reads the setting | Whichever side reads it | that side's jobs |

The lint job covers shell scripts and Python sources, including the optional
engine. The Bats job checks Linux commands; `openvino-protocol` checks the
adapter without a GPU or model download. The Windows job covers PowerShell and
C# plus the shared HTTP protocol on Windows. The macOS job builds the Swift
targets and runs the Swift checks and `tests/mac.bats`. A separate geometry
check reads the Windows and macOS copies of the indicator from Linux to catch
drift in shared drawing constants. New scripts need a recognized shebang and
must be included in the relevant workflow glob.

Note that CI triggers only on pushes to `main` and on pull requests. A feature
branch gets no run of its own — open the pull request to get one.

## Getting started

Linux:

```bash
git clone https://github.com/MrTorriz/sayit.git
cd sayit
./install.sh            # builds whisper.cpp, downloads models, creates .env
./bin/test-pipeline     # end-to-end smoke test (no microphone needed)
```

Windows:

```powershell
git clone https://github.com/MrTorriz/sayit.git
cd sayit
.\win\install.ps1       # checks prerequisites, builds whisper.cpp, creates .env
.\win\sayit-doctor.ps1  # reports what resolved and what did not
```

Full walkthroughs: [docs/INSTALL-LINUX.md](docs/INSTALL-LINUX.md),
[docs/INSTALL-WINDOWS.md](docs/INSTALL-WINDOWS.md) and
[docs/INSTALL-MACOS.md](docs/INSTALL-MACOS.md). On macOS, `./install.sh` and
`./bin/test-pipeline` are the same two commands as on Linux.

You do **not** need a working install to work on most of the code. The Linux
test suite and the Windows test suite both run without a microphone, a model
or a whisper.cpp build — see the two check lists below.

## Checks for a Linux change

All three run on any Linux machine. None needs a microphone, a compositor,
`ydotool`, a model or a whisper.cpp build.

```bash
# 1. Syntax, dispatched by shebang — the same loop CI runs
for f in bin/* install*.sh tests/*.sh docs/*.py engines/openvino/*.py; do
    [ -f "$f" ] || continue
    case "$(head -1 "$f")" in
        *python*)     python3 -m py_compile "$f" ;;
        *bash*|*/sh)  bash -n "$f" ;;
        *)            echo "no known interpreter: $f" >&2; exit 1 ;;
    esac
done

# 2. shellcheck over the shell scripts only
scripts=()
for f in bin/* install*.sh tests/*.sh docs/*.py engines/openvino/*.py; do
    [ -f "$f" ] || continue
    case "$(head -1 "$f")" in *bash*|*/sh) scripts+=("$f") ;; esac
done
shellcheck "${scripts[@]}"

# 3. The bats suite
bats tests/

# 4. Only if you changed the overlay's pill: the logo is generated from it
python3 docs/build-logo.py --check
```

Step 4 exists because the logo is not a separate drawing. `docs/logo.svg` is
the overlay's pill, written out of the overlay's own constants by
`docs/build-logo.py`. Change `WIDTH`, `MARK_SCALE`, `BAR_MAX_U`, `LAMP_LIT` or
the wordmark outlines and the check fails; rerun the script without `--check`
and commit what it writes. The two were maintained separately once, and the
README ended up showing a mark the product had stopped drawing.

The README's artwork follows the same rule where it can.
`docs/make-social-preview.py` renders the social card from the wordmark in a
headless Chrome or Chromium; rerun it after changing the logo, look at the
result, commit it, and upload it under Settings > General > Social preview.
The demo (`docs/sayit-demo.gif`) and the pictures of the Mac app are taken
from the running app with example data, never a real history: redo them when
what they show changes.

The shebang filter in steps 1 and 2 is not decoration. `bin/sayit-overlay` and
`bin/sayit-history-store` are Python, and a plain `shellcheck bin/*` fails on
them with `SC1071` before it has checked anything else.

Requirements: bash 5.0 or newer, shellcheck, bats 1.4 or newer, plus `jq`,
`perl` and `python3` — the suite uses all three through the scripts under
test. Every system tool that touches hardware (`pw-record`, `pactl`,
`notify-send`, `ydotool`) is replaced by a stub on a cut-down `PATH`, and the
overlay tests clear `WAYLAND_DISPLAY` so no window is ever created.

## Checks for a macOS change

These need a Mac with the Xcode Command Line Tools, plus `brew install bash
shellcheck bats-core`. None needs a microphone, a permission grant or a model.

```bash
# 1. Syntax and shellcheck over the macOS shell scripts (and bin/, as for Linux)
bash -n mac/install.sh mac/sayit-doctor
shellcheck mac/install.sh mac/sayit-doctor

# 2. Compile the three Swift targets exactly as mac/install.sh does
out=$(mktemp -d); t="$(uname -m)-apple-macos14.0"
swiftc -O -swift-version 5 -target "$t" mac/Sources/Common/*.swift mac/Sources/Rec/*.swift -o "$out/sayit-rec"
swiftc -O -swift-version 5 -target "$t" mac/Sources/Paste/main.swift -o "$out/sayit-paste"
swiftc -O -swift-version 5 -target "$t" mac/Sources/Common/*.swift mac/Sources/Agent/*.swift -o "$out/Sayit"

# 3. The Swift unit tests
mac/tests/run.sh

# 4. The macOS bats tests (bats tests/ as well for a change in bin/)
bats tests/mac.bats

# 5. The pill's geometry against the overlay
python3 docs/check-geometry.py
```

Swift in `mac/` is compiled by `swiftc` alone — no Xcode project, no package
manager — and each program keeps a header comment covering usage and exit
codes. Darwin branches in `bin/` test `$OSTYPE == darwin*` and must leave the
Linux path untouched. `Sayit.app` reads `.env` as data; keep it that way.

## Checks for a Windows change

These need a real Windows machine. There is no cross-platform substitute:
`Add-Type` compiles against the in-box C# compiler, and PSScriptAnalyzer and
Pester run against Windows PowerShell. None of them needs a microphone — the
suite refuses to open one by design.

```powershell
# 1. Parse every script (parse only, nothing is executed)
$failed = $false
Get-ChildItem win -Recurse -Filter *.ps1 | ForEach-Object {
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$errors) | Out-Null
    if ($errors) { $failed = $true; Write-Host "$($_.Name): $($errors[0].Message)" }
}
if ($failed) { Write-Host 'parse errors above' }

# 2. Compile the C# helpers, as CI does
. .\win\lib\common.ps1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition (Read-Utf8Text "win\lib\Recorder.cs") -Language CSharp
Add-Type -TypeDefinition (Merge-CSharpSources -Sources @(
           (Read-Utf8Text "win\lib\Trigger.cs"),
           (Read-Utf8Text "win\lib\Injector.cs"))) `
         -Language CSharp -ReferencedAssemblies 'System.Windows.Forms','System.Drawing'
Add-Type -TypeDefinition (Read-Utf8Text "win\lib\RawInput.cs") `
         -Language CSharp -ReferencedAssemblies 'System.Windows.Forms','System.Drawing'

# 3. Static analysis, errors only
Invoke-ScriptAnalyzer -Path win -Recurse -Severity Error

# 4. The Pester suite
.\win\tests\Invoke-Tests.ps1
```

Requirements: Windows PowerShell 5.1, PSScriptAnalyzer, and Pester 5.0 or
newer. Windows ships Pester 3.4.0, which reads `Should -Be` as a positional
argument rather than an operator and would report nonsense;
`Invoke-Tests.ps1` refuses to run under it and prints the install command.

`Trigger.cs` and `Injector.cs` must be compiled together — `Injector`
references a type from `Trigger` — and plain concatenation is not valid C#,
which is why `Merge-CSharpSources` hoists the `using` directives first.

## Machine checks, when you have a working install

Neither of these runs in CI, and neither is required for a change CI can
judge. They check your machine, not your diff.

```bash
./bin/test-pipeline           # Linux and macOS: synthetic voice through the whole pipeline
./bin/sayit doctor            # Linux and macOS: read-only check of the recording path
```

```powershell
.\win\sayit-doctor.ps1        # Windows: same job for the Windows path
```

`test-pipeline` needs `espeak-ng` and a working `bin/sayit-transcribe`, so in
practice a completed `./install.sh`. It opens no microphone: it synthesises
the test audio with `espeak-ng` and feeds the WAV straight to the transcriber.

`bin/sayit doctor` reads and reports; it starts no recording and writes
nothing. Note that it sources `.env` as shell, which is a property of the
config format on Linux. The Windows doctor is read-only in the same sense —
it opens no capture stream and executes none of the fixes it suggests — but it
does create its own state directories on first run, so it is not quite
"touches nothing".

Neither dumps `.env`, the wordlist or dictated text, and neither prints the
values of `INITIAL_PROMPT` or `SUPPRESS_REGEX`. Both do print resolved local
paths, device names and most setting values, so treat their output as
something to read before sharing, not as pre-sanitised.

## What nothing can check

Recording, Bluetooth profile switching, `ydotool`/uinput injection, the
layer-shell overlay, the Windows input hook, scheduled-task registration, and
on macOS the event tap, the permission prompts, capture, the paste and the
LaunchAgents are all hardware- or session-bound, and both suites deliberately exclude
them: opening the microphone from a test run is not acceptable in a dictation
tool. A change in that territory needs a note in the pull request saying
which machine and desktop you exercised it on.

## Code style

### Shared

- All code, comments and documentation in English. No emojis.
- Errors go to stderr, and a failure exits non-zero.
- A new setting needs all three: a default in `.env.example`, a row in
  [docs/CONFIGURATION.md](docs/CONFIGURATION.md), and the code that reads it.
- Documentation that overstates is a defect, not marketing. Do not describe a
  behaviour the code does not have.

### Linux (`bin/`)

- Bash by default: `#!/usr/bin/env bash`, `set -euo pipefail`, and a header
  comment covering usage, arguments and exit codes.
- Bash 5.0 or newer. `EPOCHREALTIME` is used by the profiling helpers, and on
  bash 4 it expands to nothing rather than failing.
- Another language only where bash genuinely cannot do the job. Today that is
  two files, both Python: `bin/sayit-overlay`, because the pill is drawn
  through GTK and layer-shell bindings, and `bin/sayit-history-store`, because
  the history needs a file lock and macOS has no `flock(1)`. The overlay's `gi`
  imports are deliberately inside functions, so the file compiles and its
  tests run without GTK installed.
  `bin/sayit-wordlist`, `bin/sayit-punctuation` and `bin/sayit-snippets` shell
  out to perl for its regex engine but are themselves bash scripts.
- CI dispatches on the shebang, so a new Python file goes through
  `py_compile` and a new shell file through `shellcheck` with no workflow
  change — as long as it lands inside one of the four globs above.

### Windows (`win/`)

- Windows PowerShell 5.1 is the target, not PowerShell 7. Every process the
  scripts start is `powershell.exe`, and CI runs the same.
- Every entry point sets `Set-StrictMode -Version 2.0` and
  `$ErrorActionPreference = 'Stop'`, dot-sources `win\lib\common.ps1`, and
  carries a header comment covering usage, parameters and exit codes.
- File IO goes through `Read-Utf8Text` / `Add-Utf8Line` / `Write-Utf8Text`.
  `Out-File -Encoding utf8` writes a BOM on 5.1, which corrupts
  `history.jsonl`.
- Paths passed to `Start-Process` go through `Format-ProcessArgument`.
  `-ArgumentList` joins its elements with spaces and quotes nothing, so an
  unquoted path with a space arrives split in two.
- The C# in `win\lib\` is written to **C# 5**. `Add-Type` on Windows
  PowerShell 5.1 uses the in-box compiler, which accepts nothing newer: no
  string interpolation, no `?.`, no expression-bodied members, no `nameof`,
  no `out var`, no `async`. Modern C# compiles in an IDE and fails in CI.

## Before opening a pull request

1. Run the checks for your platform, from the matching list above.
2. Update the documentation if behaviour or flags changed: the README when it
   affects the landing page, the relevant document under `docs/`, and the
   script's own header comment.
3. Keep the pull request focused on one change.
4. Describe what changed and why. Reviewers should not have to
   reverse-engineer intent from the diff.

## Scope

Deliberate non-goals — pull requests for these will be declined: cloud STT
backends, wake-word activation, and GUI frontends. Speech recognition stays on
the machine and everything is driven from the command line. The one optional
step that sends anything anywhere is `LLM_CLEANUP`, which POSTs text to a
configurable URL and is off by default; see
[docs/CONFIGURATION.md](docs/CONFIGURATION.md#settings).

## Optional Linux engine checks

Run `python -m unittest discover -s engines/openvino -v` with NumPy installed.
These tests need no model or GPU: they cover HTTP/audio validation, prompt
handling, silence/fallback behavior, model integrity, service selection,
dictation locking and rollback. CI runs them in a separate Python job.

For inference changes, also run `./bin/sayit-openvino --check` and speech/silence
requests on supported hardware. A passing protocol suite does not establish
GPU compatibility or transcription quality. Keep model files, personal audio,
transcripts, `.env`, wordlists and snippets outside commits.
