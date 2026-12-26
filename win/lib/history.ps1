# history.ps1 - the one writer of history.jsonl, dot-sourced by sayit.ps1 and by
# sayit-history.ps1. The Windows counterpart of bin/sayit-history-store, with
# the same rules, so a history file means the same on every platform:
#
#   HISTORY=0            no text is kept, only the numbers
#   HISTORY_TEXT_DAYS=N  the text goes after N days, a whole number from 1;
#                        empty keeps it. Any other value removes nothing,
#                        because removed text cannot be brought back
#
# An entry whose text has gone keeps every other field, so the statistics stay
# right, and its line, so the numbers sayit-history.ps1 shows do too. A line
# that is not an entry may hold part of one (a crash mid-write): it is as old as
# the entry after it, and is emptied when that one's text goes.
#
# Every reader and writer holds a named mutex. Pruning puts a new file in the
# old one's place, so without it an entry appended in between would be lost,
# and Windows refuses to replace a file that somebody is reading.
#
# Requires lib\common.ps1 to have been dot-sourced already. Nothing here ever
# logs an exception's message: the JSON parser quotes the line it failed on.

# --- Settings ---------------------------------------------------------------

# KeepText  $false with HISTORY=0
# Days      how long the text is kept; 0 = for good
# Invalid   the value of HISTORY_TEXT_DAYS when it is not a number of days
function Get-HistoryRetention {
    param([Parameter(Mandatory)][hashtable]$Env)
    $value = Get-Setting -Env $Env -Name 'HISTORY_TEXT_DAYS'
    $days = 0
    $invalid = ''
    if ($value -match '^[0-9]{1,9}$' -and [int]$value -ge 1) {
        # Past a century it is a way of writing "forever", and dates run out.
        if ([int]$value -le 36500) { $days = [int]$value }
    } elseif ($value) {
        $invalid = $value
    }
    return [pscustomobject]@{
        KeepText = (Get-Setting -Env $Env -Name 'HISTORY' -Default '1') -ne '0'
        Days     = $days
        Invalid  = $invalid
    }
}

# --- Lock -------------------------------------------------------------------

# $null when it could not be had in 15 s. Windows releases a named mutex when
# its holder dies, so a killed process cannot wedge the history.
function Enter-HistoryLock {
    $m = New-Object System.Threading.Mutex($false, 'Local\sayit-history')
    try {
        if (-not $m.WaitOne(15000)) { $m.Dispose(); return $null }
    } catch [System.Threading.AbandonedMutexException] {
        # The previous holder died holding it; ownership passes to us.
    }
    return $m
}

function Exit-HistoryLock {
    param($Mutex)
    if (-not $Mutex) { return }
    try { $Mutex.ReleaseMutex() } catch { }
    $Mutex.Dispose()
}

# --- Entries ----------------------------------------------------------------

# ConvertFrom-Json throws on malformed JSON, and a valid JSON scalar or array is
# just as unusable here as a broken line. Both come back as $null.
function ConvertTo-Entry {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Line)
    try {
        $obj = $Line | ConvertFrom-Json
    } catch {
        return $null
    }
    if ($null -eq $obj -or $obj -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    return $obj
}

# Strict mode turns a missing property into a terminating error, so every field
# read goes through here.
function Get-Field {
    param($Entry, [Parameter(Mandatory)][string]$Name, $Default)
    if ($null -eq $Entry) { return $Default }
    $prop = $Entry.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value) { return $Default }
    return $prop.Value
}

# When an entry was written, as yyyy-MM-ddTHH:mm:ss, or '' when it does not say.
# Stamps in that form sort as text, so nothing has to be parsed to compare two.
function Get-EntryStamp {
    param($Entry)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $value = Get-Field -Entry $Entry -Name 'time' -Default ''
    # Newer PowerShell versions turn the string into a date by themselves.
    if ($value -is [DateTime]) { return $value.ToString('yyyy-MM-ddTHH:mm:ss', $inv) }
    $stamp = [string]$value
    if ($stamp.Length -lt 19) { return '' }
    $stamp = $stamp.Substring(0, 10) + 'T' + $stamp.Substring(11, 8)
    $parsed = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($stamp, 'yyyy-MM-ddTHH:mm:ss', $inv,
            [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) { return '' }
    return $stamp
}

# --- Reading and writing ----------------------------------------------------

# The leading comma keeps the pipeline from unrolling the array: an empty
# history would otherwise come back as $null and strict mode would then reject
# every .Count on it.
function Read-HistoryLines {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return ,@() }
    $lock = Enter-HistoryLock
    try {
        return ,[System.IO.File]::ReadAllLines($Path, [System.Text.UTF8Encoding]::new($false))
    } finally {
        Exit-HistoryLock $lock
    }
}

# One dictation. Old text goes in the same breath; when that fails the entry is
# written all the same.
function Add-HistoryEntry {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Entry,
        [Parameter(Mandatory)]$Retention
    )
    if (-not $Retention.KeepText) { $Entry.Remove('text') }
    $line = $Entry | ConvertTo-Json -Compress
    $lock = Enter-HistoryLock
    try {
        Add-Utf8Line -Path $Path -Line $line
        if ($lock) {
            try {
                Remove-ExpiredText -Path $Path -Retention $Retention | Out-Null
            } catch {
                Write-SayitError "history: old text not removed ($($_.Exception.GetType().Name))"
            }
        }
    } finally {
        Exit-HistoryLock $lock
    }
}

# Applies the settings now. Returns how many entries lost their text.
function Update-History {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Retention)
    $lock = Enter-HistoryLock
    if (-not $lock) { throw 'The history is in use.' }
    try {
        return (Remove-ExpiredText -Path $Path -Retention $Retention)
    } finally {
        Exit-HistoryLock $lock
    }
}

# Under the lock, so a pruning going on cannot put the old content back.
function Clear-HistoryFile {
    param([Parameter(Mandatory)][string]$Path)
    $lock = Enter-HistoryLock
    if (-not $lock) { throw 'The history is in use.' }
    try {
        Write-Utf8Text -Path $Path -Text ''
        [System.IO.File]::Delete("$Path.tmp")
    } finally {
        Exit-HistoryLock $lock
    }
}

# --- Pruning ----------------------------------------------------------------

# Call it with the lock held. Returns how many entries lost their text.
function Remove-ExpiredText {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Retention)

    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    # Left by a pruning that was killed: a copy of the text in it. Delete says
    # nothing about a file that is not there, unlike Remove-Item, whose hidden
    # errors still count as errors for the trigger's worker.
    [System.IO.File]::Delete("$Path.tmp")

    $all = -not $Retention.KeepText
    if (-not $all -and $Retention.Days -lt 1) { return 0 }
    $cutoff = ''
    if (-not $all) {
        $cutoff = (Get-Date).AddDays(-$Retention.Days).ToString('yyyy-MM-ddTHH:mm:ss',
            [System.Globalization.CultureInfo]::InvariantCulture)
    }

    # The way the scripts write an entry. Parsing JSON costs far more than this
    # match, and most lines need no more: they are new enough, or without text.
    $written = New-Object System.Text.RegularExpressions.Regex(
        '^\{\s*"time"\s*:\s*"([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})".*\}$')

    $lines = [System.IO.File]::ReadAllText($Path, [System.Text.UTF8Encoding]::new($false)).Split([char]10)
    $when = ''      # of the nearest later entry that says
    $removed = 0
    $changed = $false
    for ($i = $lines.Length - 1; $i -ge 0; $i--) {
        $line = $lines[$i].Trim()
        if ($line -eq '') { continue }
        $m = $written.Match($line)
        if ($m.Success) {
            $stamp = $m.Groups[1].Value
            if ((-not $all -and [string]::CompareOrdinal($stamp, $cutoff) -ge 0) -or
                $line.IndexOf('"text"', [System.StringComparison]::Ordinal) -lt 0) {
                $when = $stamp
                continue
            }
        }
        $entry = ConvertTo-Entry -Line $line
        $stamp = Get-EntryStamp -Entry $entry
        if ($stamp) { $when = $stamp }
        if (-not $all -and ($when -eq '' -or [string]::CompareOrdinal($when, $cutoff) -ge 0)) { continue }
        if ($null -eq $entry) {
            $lines[$i] = ''
            $changed = $true
        } elseif ($null -ne $entry.PSObject.Properties['text']) {
            $entry.PSObject.Properties.Remove('text')
            $lines[$i] = $entry | ConvertTo-Json -Compress
            $changed = $true
            $removed++
        }
    }
    if ($changed) { Set-HistoryContent -Path $Path -Text ($lines -join "`n") }
    return $removed
}

# The history's new content, whole or not at all. File.Replace gives the new
# file the old one's access rights.
function Set-HistoryContent {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $tmp = "$Path.tmp"
    try {
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($Text)
        $fs = New-Object System.IO.FileStream($tmp, [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        try {
            $fs.Write($bytes, 0, $bytes.Length)
            $fs.Flush($true)
        } finally {
            $fs.Dispose()
        }
        for ($attempt = 1; ; $attempt++) {
            try {
                # $null would arrive as an empty string, which is not a path.
                [System.IO.File]::Replace($tmp, $Path, [NullString]::Value)
                return
            } catch {
                # Windows can fail between its two steps, with the old file
                # gone and the new one not yet in its place.
                if (-not (Test-Path -LiteralPath $Path)) {
                    [System.IO.File]::Move($tmp, $Path)
                    return
                }
                # A virus scanner or a backup may be reading the file.
                if ($attempt -ge 5) { throw }
                Start-Sleep -Milliseconds 50
            }
        }
    } finally {
        # Never a copy of the text left behind - unless it is the only one.
        if (Test-Path -LiteralPath $Path) {
            try { [System.IO.File]::Delete($tmp) } catch { }
        }
    }
}
