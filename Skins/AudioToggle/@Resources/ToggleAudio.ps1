# ============================================================================
# AudioToggle v4.2 - switches audio output between Realtek speakers and C-Media USB headphones.
#
# - Runs once per click and exits; Rainmeter does not poll the audio state.
# - FAST PATH: after the first full detection, device IDs are stored in ids.cache.
#   Both device states are then read directly from the registry. A normal switch
#   needs only two SoundVolumeView calls: enable the target, then set it as default
#   while disabling the previous device.
# - FULL PATH: used on first run or whenever the fast path cannot safely decide.
#   It enumerates render devices, verifies the target becomes Active, and only then
#   disables the previous device.
# - No diagnostic files are written.
# ============================================================================
param(
    [ValidateSet('toggle', 'query', 'list')]
    [string]$Mode = 'toggle',
    [switch]$Echo
)

$ErrorActionPreference = 'Stop'

# =============================== CONFIGURATION ==============================
$HeadphoneGuid  = '54b23014-ddaf-4897-9a61-61f62e4e37bb'  # Confirmed C-Media endpoint GUID.
$HeadphoneMatch = '*C-Media*'     # Fallback if the GUID is not found.
$SpeakersMatch  = '*Realtek*'     # Speakers adapter name.
$SpeakersGuid   = ''              # Optional: set this to bypass name-based detection.

$ConfigName = 'AudioToggle'       # Skin folder name.
$MeterName  = 'MeterToggle'       # Meter name in AudioToggle.ini.
$LabelSpeakersActive   = '[\xe7f6]'  # Speakers active: show the headphone icon (next target).
$LabelHeadphoneActive  = '[\xe995]'  # Headphones active: show the speaker icon (next target).
$LabelError            = 'AUDIO: ERROR'
# ============================================================================

$Here  = $PSScriptRoot
$Svv   = Join-Path $Here 'SoundVolumeView.exe'
$Cache = Join-Path $Here 'ids.cache'

function Set-Label([string]$Text) {
    try {
        $candidates = @(
            (Join-Path ${env:ProgramFiles(x86)} 'Rainmeter\Rainmeter.exe'),
            (Join-Path $env:ProgramFiles 'Rainmeter\Rainmeter.exe')
        )
        $rm = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
        if (-not $rm) { return }
        & $rm '!SetOption' $MeterName 'Text' $Text $ConfigName | Out-Null
        & $rm '!UpdateMeter' $MeterName $ConfigName | Out-Null
        & $rm '!Redraw' $ConfigName | Out-Null
    }
    catch { }
}

# Run SoundVolumeView and wait for it (30-second timeout; terminate it if it hangs).
# Use System.Diagnostics.Process directly; it is faster than Start-Process -Wait in Windows PowerShell 5.1.
function Start-Svv([string]$ArgLine) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Svv
    $psi.Arguments = $ArgLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    if (-not $p.WaitForExit(30000)) {
        try { $p.Kill() } catch { }
        return -1
    }
    return $p.ExitCode
}

function Invoke-Svv([string]$ArgLine) {
    [void](Start-Svv $ArgLine)
}

# ---------------------------------------------------------------------------
# Read the device state directly from the registry (fast path). Returns Active, Disabled, Unplugged, etc., or $null.
# <REGISTRY_STATE>
function Get-RegState([string]$ItemId) {
    try {
        $m = [regex]::Match($ItemId, '\{([0-9a-fA-F\-]{36})\}\s*$')
        if (-not $m.Success) { return $null }
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        $k = $base.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{' + $m.Groups[1].Value + '}')
        if (-not $k) { return $null }
        $v = $k.GetValue('DeviceState')
        $k.Close()
        if ($null -eq $v) { return $null }
        switch ([int]$v) { 1 { 'Active' } 2 { 'Disabled' } 4 { 'Not present' } 8 { 'Unplugged' } default { 'code' + $v } }
    }
    catch { $null }
}
# </REGISTRY_STATE>

function Wait-Reg([string]$ItemId, [scriptblock]$Condition, [int]$TimeoutMs) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    do {
        $s = Get-RegState $ItemId
        if (& $Condition $s) { return $true }
        Start-Sleep -Milliseconds 40
    } while ($sw.ElapsedMilliseconds -lt $TimeoutMs)
    return $false
}

function Read-Cache {
    if (-not (Test-Path -LiteralPath $Cache)) { return $null }
    $ids = @{}
    foreach ($l in (Get-Content -LiteralPath $Cache)) {
        if ($l -match '^(hp|sp)=(.+)$') { $ids[$Matches[1]] = $Matches[2].Trim() }
    }
    if ($ids['hp'] -and $ids['sp']) { return $ids }
    return $null
}

function Save-Cache([string]$HpId, [string]$SpId) {
    try {
        $c = Read-Cache
        if ($c -and $c['hp'] -eq $HpId -and $c['sp'] -eq $SpId) { return }
        Set-Content -LiteralPath $Cache -Value @(('hp=' + $HpId), ('sp=' + $SpId)) -Encoding ASCII
    }
    catch { }
}

# Read the cache and registry. Return $null when the state cannot be determined safely.
function Get-FastState {
    $ids = Read-Cache
    if (-not $ids) { return $null }
    $hs = Get-RegState $ids['hp']
    $ss = Get-RegState $ids['sp']
    if ($null -eq $hs -or $null -eq $ss) { return $null }
    [pscustomobject]@{ HpId = $ids['hp']; SpId = $ids['sp']; Hs = $hs; Ss = $ss }
}

# Fast click path. $true means the switch completed; $false requests the full path.
function Invoke-FastToggle {
    $f = Get-FastState
    if (-not $f) { return $false }

    if ($f.Hs -eq 'Disabled' -and $f.Ss -eq 'Active')     { $tId = $f.HpId; $oId = $f.SpId; $name = 'HEADPHONES' }
    elseif ($f.Ss -eq 'Disabled' -and $f.Hs -eq 'Active') { $tId = $f.SpId; $oId = $f.HpId; $name = 'SPEAKERS' }
    else { return $false }

    Invoke-Svv ('/ShowDisabledDevices 1 /Enable "{0}"' -f $tId)
    if (-not (Wait-Reg $tId { param($s) $s -eq 'Active' } 8000)) {
        return $false
    }

    Invoke-Svv ('/SetDefault "{0}" all /ShowDisabledDevices 1 /Disable "{1}"' -f $tId, $oId)

    if ($name -eq 'HEADPHONES') { Set-Label $LabelHeadphoneActive } else { Set-Label $LabelSpeakersActive }
    return $true
}

# ---------------------------------------------------------------------------
# Full path: enumerate all output devices, including disabled and unplugged devices.
function Get-Devices {
    $cols = 'Name,Type,Direction,Device Name,Command-Line Friendly ID,Item ID,Device State,Default,Default Multimedia,Default Communications'
    $argLine = '/SaveFileEncoding 3 /ShowDisabledDevices 1 /ShowUnpluggedDevices 1 /scomma "" /Columns "{0}"' -f $cols

    # SoundVolumeView supports writing CSV to standard output when the filename is empty.
    # Capture it in memory so the skin does not create a temporary file.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Svv
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $process = $null
    try {
        $process = [System.Diagnostics.Process]::Start($psi)
        $outputTask = $process.StandardOutput.ReadToEndAsync()
        $errorTask = $process.StandardError.ReadToEndAsync()

        if (-not $process.WaitForExit(30000)) {
            try { $process.Kill() } catch { }
            throw 'SoundVolumeView timed out while retrieving the audio device list.'
        }

        $csvText = $outputTask.Result
        $errorText = $errorTask.Result
        if ($process.ExitCode -ne 0) {
            throw ('SoundVolumeView failed to retrieve the audio device list (exit code ' + $process.ExitCode + '). ' + $errorText)
        }
        if ([string]::IsNullOrWhiteSpace($csvText)) {
            throw 'SoundVolumeView returned an empty audio device list.'
        }

        $csvLines = $csvText -split "`r?`n" | Where-Object { $_.Length -gt 0 }
        $rows = @($csvLines | ConvertFrom-Csv)
        @($rows | Where-Object { $_.'Type' -eq 'Device' -and $_.'Direction' -eq 'Render' })
    }
    finally {
        if ($process) { $process.Dispose() }
    }
}

function Test-IsDefault($d) { -not [string]::IsNullOrWhiteSpace($d.'Default') }

function Get-Pair {
    $all = @(Get-Devices)
    if ($all.Count -eq 0) { throw 'No audio output devices were found.' }

    $hp = @($all | Where-Object { $_.'Item ID' -like ('*' + $HeadphoneGuid + '*') })
    if ($hp.Count -eq 0) {
        $hp = @($all | Where-Object { $_.'Device Name' -like $HeadphoneMatch -or $_.'Name' -like $HeadphoneMatch })
    }

    if ($SpeakersGuid) {
        $sp = @($all | Where-Object { $_.'Item ID' -like ('*' + $SpeakersGuid + '*') })
    }
    else {
        $sp = @($all | Where-Object {
                ($_.'Device Name' -like $SpeakersMatch -or $_.'Name' -like $SpeakersMatch -or $_.'Command-Line Friendly ID' -like $SpeakersMatch) -and
                ($_.'Item ID' -notlike ('*' + $HeadphoneGuid + '*'))
            })
        if ($sp.Count -gt 1) {
            $narrow = @($sp | Where-Object { $_.'Name' -like 'Speakers*' })
            if ($narrow.Count -ge 1) { $sp = $narrow }
        }
    }

    if ($hp.Count -ne 1 -or $sp.Count -ne 1) {
        if ($Echo) {
            foreach ($d in $all) {
                Write-Host ('Name="{0}" | Device="{1}" | State={2} | Default="{3}" | ID={4}' -f $d.'Name', $d.'Device Name', $d.'Device State', $d.'Default', $d.'Item ID')
            }
        }
        throw 'Could not identify exactly one headphone and one speaker. Set $SpeakersGuid in ToggleAudio.ps1 to the speaker endpoint ID.'
    }
    [pscustomobject]@{ Headphone = $hp[0]; Speakers = $sp[0]; All = $all }
}

function Get-ById([string]$ItemId) {
    @(Get-Devices) | Where-Object { $_.'Item ID' -eq $ItemId } | Select-Object -First 1
}

function Wait-For([string]$ItemId, [scriptblock]$Condition, [int]$TimeoutMs) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    do {
        $d = Get-ById $ItemId
        if ($d -and (& $Condition $d)) { return $d }
        Start-Sleep -Milliseconds 250
    } while ($sw.ElapsedMilliseconds -lt $TimeoutMs)
    return $null
}

# ================================ MAIN =====================================
$mutex  = New-Object System.Threading.Mutex($false, 'Local\RainmeterAudioToggleMutex')
$locked = $false
try {
    $locked = $mutex.WaitOne(0)
    if (-not $locked) { if ($Echo) { Write-Host 'Ignored: another switch is already running.' }; exit 10 }



    if (-not (Test-Path -LiteralPath $Svv)) { throw ('SoundVolumeView.exe was not found at: ' + $Svv) }

    # ---- Try the fast path first ----
    if ($Mode -eq 'toggle') {
        if (Invoke-FastToggle) { exit 0 }
    }
    elseif ($Mode -eq 'query') {
        $f = Get-FastState
        if ($f) {
            if ($f.Hs -eq 'Active' -and $f.Ss -ne 'Active')     { Set-Label $LabelHeadphoneActive; exit 0 }
            elseif ($f.Ss -eq 'Active' -and $f.Hs -ne 'Active') { Set-Label $LabelSpeakersActive; exit 0 }
        }
    }

    if ($Mode -eq 'list') {
        $all = @(Get-Devices)
        $txt = $all | Select-Object @{n = 'Name'; e = { $_.'Name' } }, @{n = 'DeviceName'; e = { $_.'Device Name' } }, @{n = 'State'; e = { $_.'Device State' } }, @{n = 'Default'; e = { $_.'Default' } }, @{n = 'ItemID'; e = { $_.'Item ID' } } | Format-Table -AutoSize | Out-String -Width 300
        Write-Host $txt
        exit 0
    }

    $pair = Get-Pair
    $hp = $pair.Headphone
    $sp = $pair.Speakers
    Save-Cache $hp.'Item ID' $sp.'Item ID'

    $hpActive = ($hp.'Device State' -eq 'Active')
    $spActive = ($sp.'Device State' -eq 'Active')

    if ($Mode -eq 'query') {
        if (($hpActive -and (Test-IsDefault $hp)) -or ($hpActive -and -not $spActive)) { Set-Label $LabelHeadphoneActive }
        else { Set-Label $LabelSpeakersActive }
        exit 0
    }

    # ---- Choose the target device ----
    if (-not $hpActive -and $spActive)      { $target = $hp; $other = $sp; $targetName = 'HEADPHONES' }
    elseif ($hpActive -and -not $spActive)  { $target = $sp; $other = $hp; $targetName = 'SPEAKERS' }
    elseif (Test-IsDefault $hp)             { $target = $sp; $other = $hp; $targetName = 'SPEAKERS' }
    else                                    { $target = $hp; $other = $sp; $targetName = 'HEADPHONES' }
    $tId = $target.'Item ID'
    $oId = $other.'Item ID'

    # ---- 1) Enable the target device ----
    if ($target.'Device State' -ne 'Active') {
        Invoke-Svv ('/ShowDisabledDevices 1 /Enable "{0}"' -f $tId)
        $t = Wait-For $tId { param($d) $d.'Device State' -eq 'Active' } 8000
        if (-not $t) {
            $now = Get-ById $tId
            throw ('The target ' + $targetName + ' did not become Active (current state: ' + $now.'Device State' + '). No device was disabled. If the state is Unplugged, reconnect the headphones. If it remains Disabled, run Rainmeter as administrator.')
        }
    }

    # ---- 2) Set the target as default and disable the previous device in ONE SoundVolumeView call ----
    # (The target has already been confirmed Active; it remains enabled even if the next command fails.)
    $cmd = '/SetDefault "{0}" all' -f $tId
    if ($other.'Device State' -eq 'Active') { $cmd += (' /ShowDisabledDevices 1 /Disable "{0}"' -f $oId) }
    Invoke-Svv $cmd

    # ---- 3) Perform one final verification ----
    $now = @(Get-Devices)
    $tn  = $now | Where-Object { $_.'Item ID' -eq $tId } | Select-Object -First 1
    if (-not ($tn -and (Test-IsDefault $tn))) {
        Invoke-Svv ('/SetDefault "{0}" all' -f $tId)
        $tn = Wait-For $tId { param($d) Test-IsDefault $d } 4000
        if (-not $tn) { throw ('The target ' + $targetName + ' is Active but could not be set as the default device. Set it manually once.') }
    }

    if ($targetName -eq 'HEADPHONES') { Set-Label $LabelHeadphoneActive } else { Set-Label $LabelSpeakersActive }
}
catch {
    if ($Mode -ne 'list') { Set-Label $LabelError }
    if ($Echo) { Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red }
    exit 1
}
finally {
    if ($locked) { try { $mutex.ReleaseMutex() } catch { } }
    $mutex.Dispose()
}
