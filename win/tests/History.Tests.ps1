# History.Tests.ps1 - how long the text of a dictation is kept: win\lib\history.ps1
# and win\sayit-history.ps1.
#
# These tests pin the same contract as tests/history.bats on the Linux side. The
# two implementations share the history file and the settings, so a divergence
# here means a text that is removed on one platform stays on the other.
#
# Everything runs on a copy of win\ in $TestDrive, with LOCALAPPDATA and APPDATA
# there too: no .env is found beside it, and the developer's own history is never
# read or written. All entries are made up.

BeforeAll {
    $script:Utf8 = New-Object System.Text.UTF8Encoding($false)
    $script:Root = Join-Path $TestDrive 'repo'
    New-Item -ItemType Directory -Force -Path $script:Root | Out-Null
    Copy-Item -LiteralPath (Resolve-Path (Join-Path $PSScriptRoot '..')).Path -Destination $script:Root -Recurse
    $script:HistoryScript = Join-Path $script:Root 'win\sayit-history.ps1'

    $script:Saved = @{}
    foreach ($name in 'LOCALAPPDATA', 'APPDATA', 'HISTORY', 'HISTORY_TEXT_DAYS') {
        $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    $env:LOCALAPPDATA = Join-Path $TestDrive 'local'
    $env:APPDATA      = Join-Path $TestDrive 'roaming'
    $script:File = Join-Path $env:LOCALAPPDATA 'sayit\history.jsonl'

    . (Join-Path $script:Root 'win\lib\common.ps1')
    . (Join-Path $script:Root 'win\lib\history.ps1')
    Initialize-SayitDirs

    # ASCII source, so the file needs no byte order mark.
    $script:Swedish = 'gammal text ' + [char]0xE5 + [char]0xE4 + [char]0xF6

    function Get-Ago {
        param([double]$Days)
        return (Get-Date).AddDays(-$Days).ToString('yyyy-MM-ddTHH:mm:ss',
            [System.Globalization.CultureInfo]::InvariantCulture)
    }

    function Add-Entry {
        param([string]$Time, [string]$Text, [int]$Words = 1)
        Add-Utf8Line -Path $script:File -Line (
            '{{"time": "{0}", "seconds": 1, "words": {1}, "text": "{2}"}}' -f $Time, $Words, $Text)
    }

    function Get-Content8 { return [System.IO.File]::ReadAllText($script:File, $script:Utf8) }

    function Get-EntryAt {
        param([int]$Line)
        return ([System.IO.File]::ReadAllLines($script:File, $script:Utf8)[$Line - 1] | ConvertFrom-Json)
    }

    function New-Retention {
        param([hashtable]$Settings = @{})
        return (Get-HistoryRetention -Env $Settings)
    }

    function New-Dictation {
        param([string]$Text)
        return [ordered]@{ time = (Get-Ago 0); seconds = 2.5; words = 3; text = $Text }
    }

    # The command itself, in a child process so its exit code is real.
    function Invoke-HistoryScript {
        param([string]$Arguments = '', [hashtable]$Settings = @{})
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName  = 'powershell.exe'
        $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" {1}' -f `
                         $script:HistoryScript, $Arguments
        $psi.UseShellExecute        = $false
        $psi.CreateNoWindow         = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $true
        $psi.StandardOutputEncoding = $script:Utf8
        foreach ($name in $Settings.Keys) { $psi.EnvironmentVariables[$name] = $Settings[$name] }
        $proc = [System.Diagnostics.Process]::Start($psi)
        $err  = $proc.StandardError.ReadToEndAsync()
        $out  = $proc.StandardOutput.ReadToEnd()
        $proc.WaitForExit()
        return [pscustomobject]@{ Code = $proc.ExitCode; Out = $out; Err = $err.Result }
    }
}

AfterAll {
    foreach ($name in $script:Saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $script:Saved[$name], 'Process')
    }
}

Describe 'Text retention' {
    BeforeEach {
        [Environment]::SetEnvironmentVariable('HISTORY', $null, 'Process')
        [Environment]::SetEnvironmentVariable('HISTORY_TEXT_DAYS', $null, 'Process')
        Get-ChildItem -LiteralPath (Split-Path $script:File) -Filter 'history.jsonl*' |
            Remove-Item -Force
    }

    It 'keeps every text without the settings' {
        Add-Entry (Get-Ago 4000) 'very old'
        $before = Get-Content8
        Update-History -Path $script:File -Retention (New-Retention) | Should -Be 0
        Get-Content8 | Should -BeExactly $before
    }

    It 'removes only the text, and only from older entries' {
        Add-Utf8Line -Path $script:File -Line (
            '{{"time": "{0}", "seconds": 4.5, "words": 9, "latency": 0.8, "app": "Mejl", "text": "{1}"}}' -f
            (Get-Ago 31), $script:Swedish)
        Add-Entry (Get-Ago 29) 'still here'
        Update-History -Path $script:File -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '30' }) | Should -Be 1
        Get-Content8 | Should -Not -Match 'gammal text'
        $old = Get-EntryAt 1
        $old.PSObject.Properties.Name -join ' ' | Should -Be 'time seconds words latency app'
        $old.seconds | Should -Be 4.5
        $old.words   | Should -Be 9
        $old.latency | Should -Be 0.8
        $old.app     | Should -Be 'Mejl'
        (Get-EntryAt 2).text | Should -Be 'still here'
    }

    It 'keeps the line numbers' {
        Add-Entry (Get-Ago 9) 'one'
        Add-Utf8Line -Path $script:File -Line ''
        Add-Utf8Line -Path $script:File -Line '{"time": "cut off, te'
        Add-Entry (Get-Ago 8) 'two'
        Add-Entry (Get-Ago 0) 'three'
        Update-History -Path $script:File -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '7' }) | Should -Be 2
        $lines = [System.IO.File]::ReadAllLines($script:File, $script:Utf8)
        $lines.Count | Should -Be 5
        $lines[2]    | Should -Be ''
        (Get-EntryAt 5).text | Should -Be 'three'
    }

    It 'empties a cut-off line with the entry after it' {
        Add-Utf8Line -Path $script:File -Line '{"time": "2020-01-01T10:00:00", "text": "half a secr'
        Add-Entry (Get-Ago 8) 'old'
        Add-Utf8Line -Path $script:File -Line '{"seconds": 1, "text": "undated'
        Add-Entry (Get-Ago 0) 'new'
        Update-History -Path $script:File -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '7' }) | Out-Null
        Get-Content8 | Should -Not -Match 'half a secr'
        # Written after the old entry and before the new one: not known to be old.
        Get-Content8 | Should -Match 'undated'
    }

    It 'takes an entry without a readable time to be as old as the one after it' {
        Add-Utf8Line -Path $script:File -Line '{"seconds": 1, "words": 1, "text": "no time, old"}'
        Add-Entry (Get-Ago 8) 'old'
        Add-Utf8Line -Path $script:File -Line '{"time": "yesterday", "words": 1, "text": "no time, last"}'
        Update-History -Path $script:File -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '7' }) | Should -Be 2
        (Get-EntryAt 3).text | Should -Be 'no time, last'
    }

    It 'removes nothing for the value <Value>' -TestCases @(
        @{ Value = '0' }, @{ Value = '-1' }, @{ Value = '30d' }, @{ Value = '1.5' }, @{ Value = 'soon' }
    ) {
        param($Value)
        Add-Entry (Get-Ago 4000) 'very old'
        $retention = New-Retention @{ HISTORY_TEXT_DAYS = $Value }
        $retention.Days    | Should -Be 0
        $retention.Invalid | Should -Be $Value
        Update-History -Path $script:File -Retention $retention | Should -Be 0
        Get-Content8 | Should -Match 'very old'
    }

    It 'takes a number of days past a century as forever' {
        $retention = New-Retention @{ HISTORY_TEXT_DAYS = '999999999' }
        $retention.Days    | Should -Be 0
        $retention.Invalid | Should -Be ''
    }

    It 'writes a dictation without its text with HISTORY=0, and removes older text' {
        Add-Entry (Get-Ago 0) 'said before'
        Add-HistoryEntry -Path $script:File -Entry (New-Dictation 'hemlig text') `
                         -Retention (New-Retention @{ HISTORY = '0' })
        Get-Content8 | Should -Not -Match '"text"'
        Get-Content8 | Should -Not -Match 'hemlig|said before'
        $entry = Get-EntryAt 2
        $entry.words   | Should -Be 3
        $entry.seconds | Should -Be 2.5
    }

    It 'applies HISTORY_TEXT_DAYS to the entries before a new dictation' {
        Add-Entry (Get-Ago 2) 'expired'
        Add-HistoryEntry -Path $script:File -Entry (New-Dictation $script:Swedish) `
                         -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '1' })
        Get-Content8 | Should -Not -Match 'expired'
        (Get-EntryAt 2).text | Should -BeExactly $script:Swedish
    }

    It 'keeps the access rights and leaves no copy behind' {
        Add-Entry (Get-Ago 9) 'old'
        # A rule for Everyone, which a new file in this folder would not have.
        $access   = [System.Security.AccessControl.AccessControlSections]::Access
        $everyone = New-Object System.Security.Principal.SecurityIdentifier('S-1-1-0')
        $acl = [System.IO.File]::GetAccessControl($script:File, $access)
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($everyone, 'Read', 'Allow')))
        [System.IO.File]::SetAccessControl($script:File, $acl)
        Set-Content -LiteralPath "$script:File.tmp" -Value 'left by a killed pruning'
        Update-History -Path $script:File -Retention (New-Retention @{ HISTORY = '0' }) | Should -Be 1
        $rules = [System.IO.File]::GetAccessControl($script:File, $access).GetAccessRules(
            $true, $false, [System.Security.Principal.SecurityIdentifier])
        @($rules | Where-Object { $_.IdentityReference -eq $everyone }).Count | Should -Be 1
        @(Get-ChildItem -LiteralPath (Split-Path $script:File) -Filter 'history*').Count | Should -Be 1
    }

    It 'saves the dictation and the old content when the pruning cannot write' {
        Add-Entry (Get-Ago 9) 'old'
        # A program that shares the file for writing but not for deletion lets an
        # entry be appended, and makes Windows refuse to replace the file.
        $reader = [System.IO.File]::Open($script:File, [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            Add-HistoryEntry -Path $script:File -Entry (New-Dictation 'ny text') `
                             -Retention (New-Retention @{ HISTORY_TEXT_DAYS = '7' })
        } finally {
            $reader.Dispose()
        }
        (Get-EntryAt 1).text | Should -Be 'old'
        (Get-EntryAt 2).text | Should -Be 'ny text'
        Test-Path -LiteralPath "$script:File.tmp" | Should -BeFalse
    }

    It 'loses no dictation to prunings and other dictations going on at once' {
        for ($i = 0; $i -lt 50; $i++) { Add-Entry (Get-Ago 9) "old $i" }
        $jobs = foreach ($w in 1..3) {
            $space = [PowerShell]::Create()
            [void]$space.AddScript({
                param($Root, $File, $Writer)
                . (Join-Path $Root 'win\lib\common.ps1')
                . (Join-Path $Root 'win\lib\history.ps1')
                $keep = [pscustomobject]@{ KeepText = $true; Days = 7; Invalid = '' }
                foreach ($i in 1..10) {
                    # Each round has something to remove, so each one replaces the file.
                    Add-HistoryEntry -Path $File -Retention ([pscustomobject]@{ KeepText = $true; Days = 0; Invalid = '' }) `
                        -Entry ([ordered]@{ time = '2020-01-01T10:00:00'; seconds = 0; words = 0; text = 'planted' })
                    Add-HistoryEntry -Path $File -Retention $keep `
                        -Entry ([ordered]@{ time = (Get-Date).ToString('s'); seconds = 1; words = 4; text = "writer $Writer entry $i" })
                }
            }).AddArgument($script:Root).AddArgument($script:File).AddArgument($w)
            [pscustomobject]@{ Shell = $space; Call = $space.BeginInvoke() }
        }
        foreach ($job in $jobs) {
            [void]$job.Shell.EndInvoke($job.Call)
            $job.Shell.Streams.Error.Count | Should -Be 0
            $job.Shell.Dispose()
        }
        $lines = [System.IO.File]::ReadAllLines($script:File, $script:Utf8)
        $lines.Count | Should -Be 110
        @($lines | Where-Object { $_ -match '"writer [1-3] entry [0-9]+"' }).Count | Should -Be 30
        @($lines | Where-Object { $_ -match 'planted|"old ' }).Count | Should -Be 0
    }
}

Describe 'sayit-history.ps1 and the text that is not kept' {
    BeforeEach {
        [Environment]::SetEnvironmentVariable('HISTORY', $null, 'Process')
        [Environment]::SetEnvironmentVariable('HISTORY_TEXT_DAYS', $null, 'Process')
        Get-ChildItem -LiteralPath (Split-Path $script:File) -Filter 'history.jsonl*' |
            Remove-Item -Force
    }

    It 'applies the setting before listing, and says when a text is not kept' {
        Add-Entry (Get-Ago 8) 'expired words' 2
        Add-Entry (Get-Ago 6) 'kept words' 2
        $r = Invoke-HistoryScript -Settings @{ HISTORY_TEXT_DAYS = '7' }
        $r.Code | Should -Be 0
        $r.Out  | Should -Match '\(text not kept\)'
        $r.Out  | Should -Match 'kept words'
        Get-Content8 | Should -Not -Match 'expired words'
    }

    It 'shows the same statistics before and after the text has gone' {
        Add-Entry (Get-Ago 40) 'old' 80
        Add-Entry (Get-Ago 3) 'new' 50
        $before = Invoke-HistoryScript -Arguments '-Stat'
        $after  = Invoke-HistoryScript -Arguments '-Stat' -Settings @{ HISTORY = '0' }
        $after.Code | Should -Be 0
        $after.Out  | Should -BeExactly $before.Out
        Get-Content8 | Should -Not -Match '"text"'
    }

    It 'prunes on request and says from how many' {
        Add-Entry (Get-Ago 8) 'old'
        Add-Entry (Get-Ago 0) 'new'
        (Invoke-HistoryScript -Arguments '-Prune').Out | Should -Match 'Nothing to remove'
        $r = Invoke-HistoryScript -Arguments '-Prune' -Settings @{ HISTORY_TEXT_DAYS = '7' }
        $r.Code | Should -Be 0
        $r.Out  | Should -Match 'Text removed from 1 entry'
    }

    It 'says so when the value is not a number of days' {
        Add-Entry (Get-Ago 4000) 'very old'
        $r = Invoke-HistoryScript -Settings @{ HISTORY_TEXT_DAYS = '30d' }
        $r.Code | Should -Be 0
        $r.Err  | Should -Match 'HISTORY_TEXT_DAYS=30d is not a number of days'
        $r.Out  | Should -Match 'very old'
    }

    It 'refuses to copy or inject an entry whose text is not kept' {
        Add-Entry (Get-Ago 0) 'older'
        Add-Utf8Line -Path $script:File -Line ('{{"time": "{0}", "seconds": 1, "words": 2}}' -f (Get-Ago 0))
        foreach ($mode in '-Copy', '-Inject') {
            $r = Invoke-HistoryScript -Arguments "$mode 2"
            $r.Code | Should -Be 1
            $r.Err  | Should -Match 'not kept'
        }
    }

    It 'empties the history with -Clear' {
        Add-Entry (Get-Ago 0) 'text'
        (Invoke-HistoryScript -Arguments '-Clear').Code | Should -Be 0
        (Get-Item -LiteralPath $script:File).Length | Should -Be 0
    }
}
