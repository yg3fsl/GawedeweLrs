@echo off
setlocal
title GawedeweLrs v4.0.1
set "CLRS_SELF=%~f0"
set "CLRS_DIR=%~dp0"
where powershell >nul 2>nul
if errorlevel 1 (
  echo Windows PowerShell was not found. This configurator needs Windows 10 or 11.
  pause
  exit /b 1
)
powershell -NoLogo -NoProfile -Command "$t=[IO.File]::ReadAllText($env:CLRS_SELF); & ([ScriptBlock]::Create($t.Substring($t.LastIndexOf('#::PS::'))))"
if errorlevel 1 pause
exit /b
#::PS::
$ErrorActionPreference = 'Stop'
$Dir      = $env:CLRS_DIR
$AppFile  = Join-Path $Dir 'GawedeweLrs-app.bin'
$FullFile = Join-Path $Dir 'GawedeweLrs-full.bin'
$LogFile  = Join-Path $Dir 'GawedeweLrs-log.txt'
$Sums = @{
    'GawedeweLrs-app.bin'  = '5A14A0299574E260AA596FF0A5535086CADBB6EB203ED13F9DD979C70BB74385'
    'GawedeweLrs-full.bin' = 'D43B272EFA12A7658E26725B8C08C88D32EBF69EA79B3A3DD192D9C14FA66C09'
}
$script:Port = $null

# Every text comes in English and Indonesian. English is the default, menu L switches and remembers.
$LangFile = Join-Path $Dir 'GawedeweLrs-language.txt'
$script:Lang = 'en'
try { if ((Get-Content -LiteralPath $LangFile -TotalCount 1 -ErrorAction Stop) -eq 'id') { $script:Lang = 'id' } } catch { }
function L([string]$en, [string]$id) { if ($script:Lang -eq 'id' -and $id) { return $id } return $en }
function Say([string]$en, [string]$id = '', [string]$color = 'Gray') { Write-Host (L $en $id) -ForegroundColor $color }
function Good([string]$en, [string]$id = '') { Write-Host ('  ' + (L $en $id)) -ForegroundColor Green }
function Bad([string]$en, [string]$id = '')  { Write-Host ('  ' + (L $en $id)) -ForegroundColor Red }
function Note([string]$en, [string]$id = '') { Write-Host ('  ' + (L $en $id)) -ForegroundColor Yellow }
function Ask-Yes([string]$en, [string]$id) { return (Read-Host ('  {0} [y/{1}]' -f (L $en $id), (L 'N' 'T'))) -match '^\s*[yY]' }
function Switch-Language {
    if ($script:Lang -eq 'en') { $script:Lang = 'id' } else { $script:Lang = 'en' }
    try { Set-Content -LiteralPath $LangFile -Value $script:Lang -Encoding ASCII } catch { }
    Good 'Language: English' 'Bahasa: Indonesia'
}
function Add-Log([string]$text) {
    try { Add-Content -LiteralPath $LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $text) -Encoding ASCII } catch { }
}

# ---------------------------------------------------------------- port ---
function Get-Ports {
    $list = @()
    try {
        foreach ($d in @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "Name LIKE '%(COM%'")) {
            if ($d.Name -match '\((COM\d+)\)') {
                $list += [pscustomobject]@{ Port = $matches[1]; Name = $d.Name; Esp = ($d.DeviceID -match 'VID_303A&PID_1001') }
            }
        }
    } catch { }
    foreach ($p in [System.IO.Ports.SerialPort]::GetPortNames()) {
        if (@($list | Where-Object { $_.Port -eq $p }).Count -eq 0) {
            $list += [pscustomobject]@{ Port = $p; Name = $p; Esp = $false }
        }
    }
    return , @($list)
}
function Select-Port([bool]$askAlways) {
    $ports = Get-Ports
    $esp = @($ports | Where-Object { $_.Esp })
    if (-not $askAlways) {
        if ($script:Port -and @($ports | Where-Object { $_.Port -eq $script:Port }).Count) { return $true }
        if ($esp.Count -eq 1) { $script:Port = $esp[0].Port; return $true }
    }
    if ($ports.Count -eq 0) {
        $script:Port = $null
        Bad 'No board found.' 'Board tidak ditemukan.'
        Say '  - Use a USB data cable, not a charge-only one.' '  - Pakai kabel USB data, bukan kabel yang hanya untuk mengisi daya.'
        Say '  - Unplug the board and plug it in again.' '  - Cabut lalu colok lagi board-nya.'
        Say '  - Still missing? Hold the BOOT button while plugging in USB, then let go.' '  - Kalau tetap tidak muncul: tahan tombol BOOT sambil mencolok USB, lalu lepas.'
        return $false
    }
    Say ''
    for ($i = 0; $i -lt $ports.Count; $i++) {
        $mark = ''
        if ($ports[$i].Esp) { $mark = L '   <- most likely the ESP32-C3' '   <- kemungkinan besar ini ESP32-C3' }
        Say ('  {0}. {1}{2}' -f ($i + 1), $ports[$i].Name, $mark) '' 'White'
    }
    $answer = (Read-Host (L '  Port number (Enter = cancel)' '  Pilih nomor port (Enter = batal)')).Trim()
    $n = 0
    if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $ports.Count) {
        $script:Port = $ports[$n - 1].Port
        return $true
    }
    return $false
}
function Open-Board {
    $s = New-Object System.IO.Ports.SerialPort($script:Port, 115200)
    # RTS without DTR would hold the ESP32-C3 in reset: leave both off.
    $s.DtrEnable = $false
    $s.RtsEnable = $false
    $s.WriteTimeout = 2000
    $s.ReadBufferSize = 65536
    $s.Encoding = New-Object System.Text.UTF8Encoding($false)
    try { $s.Open() }
    catch {
        $s.Dispose()
        throw (L "Cannot open port $($script:Port). Close other programs that use it (serial monitor, Arduino, web flasher), then try again." "Port $($script:Port) tidak bisa dibuka. Tutup program lain yang memakainya (serial monitor, Arduino, web flasher), lalu coba lagi.")
    }
    return $s
}
function Close-Board($s) { try { $s.Dispose() } catch { } }
# Sends a command and returns the first line that matches, or $null.
function Send-Board([string]$command, [string]$pattern, [int]$tries = 4) {
    $s = Open-Board
    try {
        $s.Write("`n")          # ends a run and whatever was typed before
        Start-Sleep -Milliseconds 300
        $s.DiscardInBuffer()
        $rest = ''
        for ($i = 0; $i -lt $tries; $i++) {
            $s.Write($command + "`n")
            $until = (Get-Date).AddMilliseconds(1500)
            while ((Get-Date) -lt $until) {
                $rest += $s.ReadExisting()
                while (($at = $rest.IndexOf("`n")) -ge 0) {
                    $line = $rest.Substring(0, $at).Trim()
                    $rest = $rest.Substring($at + 1)
                    if ($line -match $pattern) { return $line }
                }
                Start-Sleep -Milliseconds 30
            }
        }
        return $null
    } finally { Close-Board $s }
}
function Explain-Silence {
    Bad 'The board does not answer.' 'Board tidak menjawab.'
    Say '  - If the firmware is not installed yet, choose menu 1.' '  - Kalau firmware belum dipasang, pilih menu 1.'
    Say '  - If you have just installed it, unplug USB, plug it in again and retry.' '  - Kalau baru saja dipasang, cabut lalu colok lagi USB-nya, kemudian coba lagi.'
}

# ------------------------------------------------------------- firmware ---
function Get-Esptool {
    $exe = Join-Path $Dir 'esptool.exe'
    if (Test-Path -LiteralPath $exe) { return @{ File = $exe; Args = ''; Write = 'write-flash' } }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    try {
        foreach ($c in @(@('py', '-3 '), @('python', ''))) {
            if (-not (Get-Command $c[0])) { continue }
            $words = @(($c[1] + '-m esptool version').Split(' '))
            $text = (& $c[0] $words 2>&1 | Out-String)
            if ($LASTEXITCODE -eq 0 -and $text -match 'v?(\d+)\.\d+') {
                $w = 'write-flash'
                if ([int]$matches[1] -lt 5) { $w = 'write_flash' }
                return @{ File = $c[0]; Args = $c[1] + '-m esptool '; Write = $w }
            }
        }
    } finally { $ErrorActionPreference = $old }
    return $null
}
function Test-Firmware([string]$path) {
    $name = Split-Path $path -Leaf
    if (-not (Test-Path -LiteralPath $path)) {
        Bad "The file $name is not in this folder." "File $name tidak ada di folder ini."
        Say '  Extract the whole ZIP into one folder first, then run the configurator from there.' '  Ekstrak dulu seluruh isi ZIP ke satu folder, lalu jalankan configurator dari sana.'
        return $false
    }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $Sums[$name]) {
        Note "$name differs from the version supplied (damaged, or your own build)." "Isi $name berbeda dari versi yang disertakan (rusak, atau build Anda sendiri)."
        return (Ask-Yes 'Install this file anyway?' 'Tetap pasang file ini?')
    }
    return $true
}
function Write-Firmware([string]$address, [string]$path) {
    $tool = Get-Esptool
    if (-not $tool) {
        Bad 'esptool.exe not found. Extract the whole ZIP into one folder, then try again.' 'esptool.exe tidak ditemukan. Ekstrak seluruh isi ZIP ke satu folder, lalu coba lagi.'
        return $false
    }
    Say ''
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $tool.File
    $info.Arguments = '{0}--chip esp32c3 --port {1} {2} {3} "{4}"' -f $tool.Args, $script:Port, $tool.Write, $address, $path
    $info.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($info)
    $p.WaitForExit()
    Say ''
    if ($p.ExitCode -eq 0) { return $true }
    Bad 'Installing the firmware failed.' 'Gagal memasang firmware.'
    Say '  Hold the BOOT button while plugging in USB, let go, then try again.' '  Tahan tombol BOOT sambil mencolok USB, lepas tombolnya, lalu ulangi.'
    Say '  The port number may change after that.' '  Nomor port bisa berubah setelah itu.'
    return $false
}
function Install-Firmware([bool]$fromScratch) {
    if (-not (Select-Port $false)) { return }
    $bound = $null
    if (-not $fromScratch) {
        Say "  Checking the board on $($script:Port) ..." "  Memeriksa board di $($script:Port) ..."
        try { $bound = Send-Board 'ELRSUID?' '^ELRSUID (SET|NONE)$' 2 } catch { Bad $_.Exception.Message; return }
    }
    if ($bound) {
        Good 'The receiver firmware is on this board already. The binding phrase will be kept.' 'Firmware receiver sudah ada di board ini. Binding phrase akan tetap tersimpan.'
        if (-not (Test-Firmware $AppFile)) { return }
        if (-not (Write-Firmware '0x10000' $AppFile)) { return }
    } else {
        if ($fromScratch) { Note 'Everything on the board will be overwritten, the binding phrase included.' 'Seluruh isi board akan ditimpa, termasuk binding phrase.' }
        else { Note 'The receiver firmware was not detected. The full firmware will be installed over what is on the board now.' 'Firmware receiver belum terdeteksi. Firmware lengkap akan dipasang dan isi board sekarang ditimpa.' }
        if (-not (Ask-Yes "Continue on $($script:Port)?" "Lanjutkan di $($script:Port)?")) { return }
        if (-not (Test-Firmware $FullFile)) { return }
        if (-not (Write-Firmware '0x0' $FullFile)) { return }
    }
    Good 'Firmware installed. Waiting for the board to start ...' 'Firmware terpasang. Menunggu board menyala ...'
    $state = $null
    $until = (Get-Date).AddSeconds(15)
    while (-not $state -and (Get-Date) -lt $until) {
        Start-Sleep -Milliseconds 1500
        try { $state = Send-Board 'ELRSUID?' '^ELRSUID (SET|NONE)$' 1 } catch { }
    }
    if (-not $state) { Explain-Silence; return }
    if ($state -eq 'ELRSUID SET') { Good 'Ready. The binding phrase is still stored. Choose menu 3 to watch the connection.' 'Siap. Binding phrase masih tersimpan. Pilih menu 3 untuk memantau koneksi.' }
    else {
        Good 'Ready. Now enter the binding phrase.' 'Siap. Sekarang isi binding phrase.'
        Set-Phrase
    }
}

# -------------------------------------------------------------- binding ---
# The same rules as the ExpressLRS web page: 4 to 6 numbers are a UID, anything else is hashed.
function Get-Uid([string]$text) {
    if ($text -match '^[0-9, ]+$') {
        $n = @($text.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d{1,3}$' -and [int]$_ -lt 256 } | ForEach-Object { [int]$_ })
        if ($n.Count -ge 4 -and $n.Count -le 6) {
            while ($n.Count -lt 6) { $n = @(0) + $n }
            return @{ Bytes = $n; Literal = $true }
        }
    }
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $all = $md5.ComputeHash((New-Object System.Text.UTF8Encoding($false)).GetBytes('-DMY_BINDING_PHRASE="' + $text + '"'))
    return @{ Bytes = @($all[0..5] | ForEach-Object { [int]$_ }); Literal = $false }
}
function Set-Phrase {
    if (-not (Select-Port $false)) { return }
    Say ''
    Say '  Type exactly the same binding phrase as in your radio (upper and lower case matter).' '  Ketik binding phrase yang sama persis dengan di remot (besar-kecil huruf berpengaruh).'
    $phrase = (Read-Host (L '  Binding phrase (Enter = cancel)' '  Binding phrase (Enter = batal)')).Trim()
    if (-not $phrase) { return }
    if ((New-Object System.Text.UTF8Encoding($false)).GetByteCount($phrase) -gt 116) { Bad 'The phrase is too long (116 characters at most).' 'Phrase terlalu panjang (maksimal 116 karakter).'; return }
    $uid = Get-Uid $phrase
    $command = 'ELRSPHRASE ' + $phrase
    if ($uid.Literal) { $command = 'ELRSUID ' + (($uid.Bytes | ForEach-Object { '{0:x2}' -f $_ }) -join '') }
    $answer = Send-Board $command '^(OK|ERR.*)$'
    if (-not $answer) { Explain-Silence; return }
    if ($answer -ne 'OK') { Bad "The board refused: $answer" "Board menolak: $answer"; return }
    Good 'Binding stored.' 'Binding tersimpan.'
    Say ('  UID: ' + ($uid.Bytes -join ',')) '' 'White'
    Say '  It must match the UID on the web page of your radio (Options / Binding tab).' '  Angka ini harus sama dengan UID di web UI remot (tab Options / Binding).'
    Say '  The receiver starts searching in about 10 seconds. Choose menu 3 to watch it.' '  Receiver mulai mencari remot sekitar 10 detik lagi. Pilih menu 3 untuk memantau.'
}
function Clear-Binding {
    if (-not (Select-Port $false)) { return }
    if (-not (Ask-Yes 'Remove the binding phrase from the receiver?' 'Hapus binding phrase dari receiver?')) { return }
    $answer = Send-Board 'ELRSUID CLEAR' '^(OK|ERR.*)$'
    if ($answer -eq 'OK') { Good 'Binding removed.' 'Binding dihapus.' } elseif ($answer) { Bad "The board refused: $answer" "Board menolak: $answer" } else { Explain-Silence }
}

# --------------------------------------------------------------- status ---
function Show-Status {
    if (-not (Select-Port $false)) { return }
    $uid = Send-Board 'ELRSUID?' '^ELRSUID (SET|NONE)$' 2
    if (-not $uid) { Explain-Silence; return }
    $tlm = Send-Board 'ELRSTLM?' '^(ELRSTLM (ON|OFF)|ERR.*)$' 2
    $ver = Send-Board 'VERSION?' '^VERSION ' 2
    Say ''
    Say "  Port            : $($script:Port)" '' 'White'
    if ($uid -eq 'ELRSUID SET') { Say '  Binding phrase  : stored' '  Binding phrase  : sudah tersimpan' 'White' } else { Say '  Binding phrase  : NOT set (menu 2)' '  Binding phrase  : BELUM diisi (menu 2)' 'Yellow' }
    if ($tlm -match '^ELRSTLM (ON|OFF)$') { $tlm = $matches[1]; Say "  Telemetry       : $tlm" "  Telemetri       : $tlm" 'White' }
    else { Say '  Telemetry       : not in this firmware (not the ESP32-C3 version)' '  Telemetri       : tidak ada di firmware ini (bukan versi ESP32-C3)' 'Yellow' }
    if ($ver -match '"revision":"([^"]*)","build_date":"([^"]*)"') {
        $rev = $matches[1]; $date = $matches[2]
        $kind = L 'other firmware' 'firmware lain'
        if ($rev -like '932372efdd01*') { $kind = L 'ELRS 4.x + 3.x version, with diagnosis' 'versi ELRS 4.x + 3.x, dengan diagnosis' }
        elseif ($rev -like 'c503317432fb*') { $kind = L 'older ELRS 4.x version, update with menu 1' 'versi ELRS 4.x yang lama, update lewat menu 1' }
        Say ('  Firmware        : {0}, {1} ({2})' -f $kind, $date, $rev.Substring(0, [Math]::Min(7, $rev.Length))) '' 'White'
    }
}
function Switch-Telemetry {
    if (-not (Select-Port $false)) { return }
    $now = Send-Board 'ELRSTLM?' '^(ELRSTLM (ON|OFF)|ERR.*)$'
    if (-not $now) { Explain-Silence; return }
    if ($now -notmatch '^ELRSTLM (ON|OFF)$') { Bad 'This firmware has no telemetry setting.' 'Firmware ini tidak punya pengaturan telemetri.'; return }
    $old = $matches[1]; $new = 'ON'
    if ($old -eq 'ON') { $new = 'OFF' }
    Say "  Telemetry is now: $old" "  Telemetri sekarang: $old"
    if ($new -eq 'OFF') { Note 'Without telemetry the radio will not show a connection.' 'Tanpa telemetri, remot tidak akan menampilkan status tersambung.' }
    if (-not (Ask-Yes "Change it to ${new}?" "Ubah menjadi ${new}?")) { return }
    $answer = Send-Board "ELRSTLM $new" '^(OK|ERR.*)$'
    if ($answer -eq 'OK') { Good "Telemetry is $new now." "Telemetri sekarang $new." } elseif ($answer) { Bad "The board refused: $answer" "Board menolak: $answer" } else { Explain-Silence }
}

# -------------------------------------------------------------- monitor ---
# The receiver reports its search in SCAN and OTHER lines (elrs_c3.h). $h adds up the last ones.
function New-Hearing { return @{ Scans = 0; Normal = 0; Inverted = 0; Packets = 0; Sf5 = 0; Sf7 = 0; Sf8 = 0; Dbm = -200; Other = ''; OtherEnd = '' } }
function Get-Advice($h) {
    if ($h.Other) {
        return @{ Key = 'phrase'; Text = @(
            (L "DIAGNOSIS: there is an ELRS $($h.Other) radio at 250 Hz, but it has a DIFFERENT BINDING PHRASE." "DIAGNOSIS: ada remot ELRS $($h.Other) di 250 Hz, tetapi BINDING PHRASE-nya BERBEDA dengan receiver."),
            (L "The UID of that radio ends in: $($h.OtherEnd). Enter the phrase again in menu 2 until the last UID number matches." "Angka terakhir UID remot itu: $($h.OtherEnd). Isi ulang phrase di menu 2 dan samakan angka terakhir UID-nya.")) }
    }
    $rates = @()
    if ($h.Sf5 -ge 2) { $rates += L '500 Hz or 333 Hz Full' '500 Hz atau 333 Hz Full' }
    if ($h.Sf7 -ge 2) { $rates += L '150 Hz or 100 Hz Full' '150 Hz atau 100 Hz Full' }
    if ($h.Sf8 -ge 2) { $rates += '50 Hz' }
    if ($rates.Count -and ($h.Normal + $h.Inverted) -lt 5) {
        return @{ Key = 'rate'; Text = @(
            (L "DIAGNOSIS: a radio is heard, but at the WRONG PACKET RATE (sounds like $($rates -join ' / '))." "DIAGNOSIS: remot terdengar, tetapi PACKET RATE-nya salah (terdengar seperti $($rates -join ' / '))."),
            (L 'In the ExpressLRS Lua script on the radio set Packet Rate to 250Hz (2.4 GHz) and Switch Mode to Wide.' 'Di Lua ExpressLRS pada remot, ubah Packet Rate menjadi 250Hz (2.4 GHz) dan Switch Mode menjadi Wide.')) }
    }
    if ($h.Scans -lt 8) { return $null }
    if ($h.Packets -ge 2) {
        return @{ Key = 'other'; Text = @(
            (L 'DIAGNOSIS: ELRS at 250 Hz is heard, but not from a radio with this phrase.' 'DIAGNOSIS: sinyal ELRS 250 Hz terdengar, tetapi bukan dari remot dengan phrase ini.'),
            (L 'Enter the binding phrase again in menu 2 and compare the UID with the web page of the radio.' 'Isi ulang binding phrase di menu 2 dan cocokkan UID-nya dengan web UI remot.')) }
    }
    if ($h.Normal + $h.Inverted -ge 3) {
        return @{ Key = 'weak'; Text = @(
            (L 'DIAGNOSIS: there is a 250 Hz signal, but it arrives damaged.' 'DIAGNOSIS: ada sinyal 250 Hz, tetapi rusak saat diterima.'),
            (L 'Keep the radio 1-2 m from the board and the board away from Wi-Fi routers, then try again.' 'Jauhkan remot 1-2 meter dari board, jauhkan board dari router Wi-Fi, lalu coba lagi.')) }
    }
    return @{ Key = 'none'; Text = @(
        (L "DIAGNOSIS: no ELRS LoRa signal on 2.4 GHz (strongest signal $($h.Dbm) dBm)." "DIAGNOSIS: tidak ada sinyal ELRS LoRa 2.4 GHz yang terdengar (sinyal terkuat $($h.Dbm) dBm)."),
        (L 'Check that the ELRS module is on for this model, is a 2.4 GHz one (not 900 MHz) and runs at 250Hz.' 'Pastikan RF modul ELRS aktif di model ini, modulnya 2.4 GHz (bukan 900 MHz), dan Packet Rate 250Hz.'),
        (L 'The modes F500, F1000, D250 and D500 are not LoRa and cannot be received.' 'Mode F500, F1000, D250, D500 bukan LoRa, jadi tidak bisa diterima.')) }
}
function Test-Key { try { return [Console]::KeyAvailable } catch { return $false } }
function Show-Monitor {
    if (-not (Select-Port $false)) { return }
    if ((Send-Board 'ELRSUID?' '^ELRSUID (SET|NONE)$' 2) -eq 'ELRSUID NONE') { Bad 'No binding phrase is set. Choose menu 2 first.' 'Binding phrase belum diisi. Pilih menu 2 dulu.'; return }
    $s = Open-Board
    Say ''
    Say '  Switch on the radio. Press any key to stop.' '  Nyalakan remot. Tekan tombol apa saja untuk berhenti.' 'White'
    Say '  The receiver starts searching after 10 seconds, so give it a moment.' '  Receiver baru mulai mencari setelah 10 detik, jadi tunggu sebentar.'
    Say ''
    Add-Log "Monitoring started on $($script:Port)"
    $begin = Get-Date; $tick = $begin; $lastPacket = $null; $lastLog = $begin
    $rest = ''; $count = 0; $version = ''; $lq = ''; $raw = $null; $width = 0
    $hear = New-Hearing; $told = ''; $reports = $false; $lastAdvice = $begin; $trying = ''
    try {
        while (Test-Key) { [void][Console]::ReadKey($true) }
        while (-not (Test-Key)) {
            Start-Sleep -Milliseconds 50
            try { $rest += $s.ReadExisting() } catch { throw (L 'The USB connection to the board was lost. Plug it in again and retry.' 'Koneksi USB ke board terputus. Colok lagi, lalu ulangi.') }
            $cut = $rest.LastIndexOf("`n")
            if ($cut -ge 0) {
                foreach ($line in $rest.Substring(0, $cut).Split("`n")) {
                    $line = $line.Trim()
                    if ($line.StartsWith('H ')) {
                        $f = $line.Split(' ')
                        if ($f.Count -eq 7 -and $f[4].Length -eq 16) {
                            $count++
                            $lastPacket = Get-Date
                            if (([Convert]::ToInt32($f[4].Substring(0, 2), 16) -band 3) -eq 0) { $raw = $f[4] }
                        }
                    } elseif ($line -match '^T \d+ \d+ \d+ (\d+) (-?\d+) (-?\d+)$') {
                        $lq = ' | LQ {0}% {1} dBm' -f $matches[1], $matches[2]
                    } elseif ($line -match '^SCAN (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (-?\d+)$') {
                        $reports = $true
                        $hear.Scans++
                        $trying = (L ' | trying ELRS {0}.x | strongest signal {1} dBm' ' | mencoba ELRS {0}.x | sinyal terkuat {1} dBm') -f $matches[1], $matches[9]
                        $hear.Normal += [int]$matches[3]; $hear.Inverted += [int]$matches[4]; $hear.Packets += [int]$matches[5]
                        $hear.Sf5 += [int]$matches[6]; $hear.Sf7 += [int]$matches[7]; $hear.Sf8 += [int]$matches[8]
                        if ([int]$matches[9] -gt $hear.Dbm) { $hear.Dbm = [int]$matches[9] }
                        Add-Log $line
                    } elseif ($line -match '^OTHER (\d+) (\d+) (\d+) (\d+) (\d+)$') {
                        $reports = $true
                        $hear.Other = $matches[1] + '.x'
                        $hear.OtherEnd = $matches[3]
                        Add-Log ('OTHER {0} - - {1} {2}' -f $matches[1], $matches[4], $matches[5])
                    } elseif ($line -match '^START (\d+) \d+$') {
                        $reports = $true
                        Add-Log $line
                        if ($matches[1] -eq '9') { Write-Host ''; Note 'The board has just restarted because its voltage dropped. Try another cable or USB port.' 'Board baru saja restart karena tegangan turun. Coba kabel atau port USB lain.' }
                        elseif ('4', '5', '6', '7' -contains $matches[1]) { Write-Host ''; $code = $matches[1]; Note "The board has just restarted by itself (code $code). Send the log if this happens again." "Board baru saja restart sendiri (kode $code). Kirim catatannya kalau ini berulang." }
                    } elseif ($line -match '^HOPLOCK \d+ \d+ \d+ ?(\d*)( \d)?$') {
                        $version = '3.x'
                        if ($matches[1] -eq '4') { $version = '4.x' }
                        Write-Host ("`r" + ('  {0:HH:mm:ss}  {1}' -f (Get-Date), $line).PadRight($width))
                        Add-Log $line
                    }
                }
                $rest = $rest.Substring($cut + 1)
            }
            $now = Get-Date
            $span = ($now - $tick).TotalSeconds
            if ($span -lt 0.5) { continue }
            $rate = [int]($count / $span)
            $count = 0; $tick = $now
            if ($lastPacket -and ($now - $lastPacket).TotalSeconds -lt 1) {
                $hear = New-Hearing; $told = ''; $lastAdvice = $now
                $sticks = ''
                if ($raw) {
                    $bits = [uint64]0
                    for ($i = 5; $i -ge 1; $i--) { $bits = $bits * 256 + [Convert]::ToInt32($raw.Substring(2 * $i, 2), 16) }
                    for ($i = 1; $i -le 4; $i++) {
                        $sticks += ' {0}:{1}' -f $i, (988 + [int](($bits % 1024) * 1024 / 1023))
                        $bits = ($bits - $bits % 1024) / 1024
                    }
                    $aux = 'OFF'
                    if ([Convert]::ToInt32($raw.Substring(12, 2), 16) -band 128) { $aux = 'ON' }
                    $sticks = ' | CH' + $sticks + ' AUX1:' + $aux
                }
                $text = (L "  CONNECTED ELRS $version | $rate packets/s" "  TERSAMBUNG ELRS $version | $rate paket/dtk") + $lq + $sticks
                $color = 'Green'
            } else {
                $lq = ''
                $text = (L '  Searching for the radio ... {0} s{1}' '  Mencari remot ... {0} detik{1}') -f [int]($now - $begin).TotalSeconds, $trying
                if ($lastPacket) { $text = L '  SIGNAL LOST, searching again ...' '  SINYAL HILANG, mencari lagi ...' }
                $color = 'Yellow'
            }
            Write-Host ("`r" + $text.PadRight($width)) -NoNewline -ForegroundColor $color
            $width = $text.Length
            if (($now - $lastLog).TotalSeconds -ge 5) { $lastLog = $now; Add-Log ($text -replace ' \| CH.*$', '').Trim() }
            if ($color -eq 'Green') { continue }
            $advice = $null
            if ($reports) { $advice = Get-Advice $hear }
            elseif (($now - $begin).TotalSeconds -ge 30) {
                $advice = @{ Key = 'silent'; Text = @(L 'The receiver reports nothing. Update its firmware with menu 1 first, then watch again.' 'Receiver tidak melaporkan apa-apa. Update firmware-nya dulu lewat menu 1, lalu pantau lagi.') }
            }
            if ($advice -and ($advice.Key -ne $told -or ($now - $lastAdvice).TotalSeconds -ge 30)) {
                Write-Host ''
                foreach ($t in $advice.Text) { Note $t }
                Say ''
                foreach ($t in $advice.Text) { Add-Log ($t -replace '(The UID of that radio ends in|Angka terakhir UID remot itu): \d+\.', '') }
                $told = $advice.Key
                $lastAdvice = $now
                $hear = New-Hearing
                $width = 0
            }
        }
        while (Test-Key) { [void][Console]::ReadKey($true) }
    } finally {
        Close-Board $s
        Write-Host ''
        Add-Log 'Monitoring stopped'
    }
    Say ''
    Say '  The log was saved in GawedeweLrs-log.txt' '  Catatan disimpan di GawedeweLrs-log.txt'
}

# --------------------------------------------------------------- wiring ---
function Show-Wiring {
    Say ''
    Say '  WIRING: ESP32-C3 SuperMini to the flight controller (FC)' '  WIRING: ESP32-C3 SuperMini ke flight controller (FC)' 'Cyan'
    Say ''
    Say '     ESP32-C3 SuperMini              Flight controller' '' 'White'
    Say '    +------------------+            +------------------+'
    Say '    |          5V      |------------|  5V              |' '' 'Red'
    Say '    |          G       |------------|  GND             |' '' 'White'
    Say '    |          21 / TX |----------->|  RX  (free UART) |' '    |          21 / TX |----------->|  RX (UART kosong)|' 'Yellow'
    Say '    |          20 / RX |<- - - - - -|  TX  (optional)  |' '    |          20 / RX |<- - - - - -|  TX  (opsional)  |' 'DarkGray'
    Say '    +------------------+            +------------------+'
    Say ''
    Say '  TX and RX cross over: pin 21 goes to an RX pad. Three wires are enough,' '  TX dan RX bersilangan: pin 21 masuk ke pad RX. Tiga kabel sudah cukup,'
    Say '  because this firmware does not use pin 20.' '  karena firmware ini tidak memakai pin 20.'
    Say ''
    Note 'Before you power it' 'Sebelum dinyalakan'
    Say '  - Take the PROPELLERS OFF.' '  - LEPAS BALING-BALING.'
    Say '  - Measure the pad: it must be 5V. Battery voltage (VBAT) destroys the ESP32-C3.' '  - Ukur pad-nya: harus 5V. Tegangan baterai (VBAT) merusak ESP32-C3.'
    Say '  - Do not plug USB into the ESP32-C3 while the FC powers it.' '  - Jangan colok USB ke ESP32-C3 selama mendapat daya dari FC.'
    Say '  - Keep the antenna away from carbon, the VTX and battery leads.' '  - Jauhkan antena dari karbon, VTX, dan kabel baterai.'
    Say ''
    [void](Read-Host (L '  Enter = Betaflight settings' '  Enter = setting Betaflight'))
    Say ''
    Note 'Betaflight' 'Betaflight'
    Say '  - Ports:    Serial Rx ON for the UART you used, then Save.' '  - Ports:    Serial Rx ON di UART yang dipakai, lalu Save.'
    Say '  - Receiver: Serial (via UART), protocol CRSF, then Save. Move the sticks to check them.' '  - Receiver: Serial (via UART), protokol CRSF, lalu Save. Gerakkan stick untuk mengecek.'
    Say '  - Modes:    ARM on AUX1.' '  - Modes:    ARM di AUX1.'
    Say '  - No stick movement? In the CLI:' '  - Stick tidak bergerak? Di CLI:'
    Say '        set serialrx_inverted = OFF'
    Say '        set serialrx_halfduplex = OFF'
    Say '        save'
    Say ''
    Note 'Failsafe test, still without propellers' 'Uji failsafe, tetap tanpa baling-baling'
    Say '  Arm, raise the throttle a little, then switch the radio OFF. The motors must stop.' '  Arm, naikkan throttle sedikit, lalu MATIKAN remot. Motor harus berhenti.'
    Say '  Do not fly if they keep running. This is an experimental receiver of unknown range.' '  Jangan terbang kalau motor tetap berputar. Ini receiver eksperimen, jangkauannya belum diketahui.'
    Say ''
    [void](Read-Host (L '  Enter = back to the menu' '  Enter = kembali ke menu'))
}

# ---------------------------------------------------------------- about ---
function Show-About {
    Say ''
    Say '  GawedeweLrs v4.0.1' '' 'Cyan'
    Say '  A modified version of ChiplessLRS for the ESP32-C3, with ExpressLRS 4.x support.' '  Versi modifikasi dari ChiplessLRS untuk ESP32-C3, dengan dukungan ExpressLRS 4.x.'
    Say ''
    Note 'Sources' 'Sumber'
    Say '  - ChiplessLRS by HoarderSam (GPL-3.0), the receiver firmware' '  - ChiplessLRS oleh HoarderSam (GPL-3.0), firmware receiver-nya'
    Say '      https://github.com/HoarderSam/ChiplessLRS'
    Say '  - ESP-SDR by ESPARGOS (GPL-3.0), which ChiplessLRS is built on' '  - ESP-SDR oleh ESPARGOS (GPL-3.0), dasar dari ChiplessLRS'
    Say '      https://espargos.net/espsdr/'
    Say '  - ExpressLRS (GPL-3.0), the radio protocol' '  - ExpressLRS (GPL-3.0), protokol radionya'
    Say '      https://github.com/ExpressLRS/ExpressLRS'
    Say '  - esptool by Espressif (GPL-2.0 or later), writes the firmware' '  - esptool oleh Espressif (GPL-2.0 atau lebih baru), untuk memasang firmware'
    Say '      https://github.com/espressif/esptool'
    Say ''
    Say '  Not an official ExpressLRS product. The changes to the source are in' '  Bukan produk resmi ExpressLRS. Perubahan kode sumbernya ada di'
    Say '  GawedeweLrs-source.patch, details in SOURCES.txt.' '  GawedeweLrs-source.patch, rinciannya di SOURCES.txt.'
    Say ''
    [void](Read-Host (L '  Enter = back to the menu' '  Enter = kembali ke menu'))
}

# ----------------------------------------------------------------- menu ---
while ($true) {
    if (-not $script:Port) {
        $found = @((Get-Ports) | Where-Object { $_.Esp })
        if ($found.Count -eq 1) { $script:Port = $found[0].Port }
    }
    $where = L 'not found yet' 'belum ditemukan'
    if ($script:Port) { $where = $script:Port }
    Say ''
    Say '  =====================================================' '' 'Cyan'
    Say '   GawedeweLrs v4.0.1                  (ELRS 4.x + 3.x)' '' 'Cyan'
    Say '   ESP32-C3 configurator, based on ChiplessLRS' '   Configurator ESP32-C3, berbasis ChiplessLRS'
    Say '  =====================================================' '' 'Cyan'
    Say "   Port: $where"
    Say ''
    Say '   1. Install / update firmware' '   1. Pasang / update firmware' 'White'
    Say '   2. Set binding phrase' '   2. Isi binding phrase' 'White'
    Say '   3. Watch the connection (live)' '   3. Pantau koneksi (live)' 'White'
    Say '   4. Receiver status' '   4. Status receiver' 'White'
    Say '   5. Telemetry ON/OFF' '   5. Telemetri ON/OFF' 'White'
    Say '   6. Remove binding phrase' '   6. Hapus binding phrase' 'White'
    Say '   7. Reinstall from scratch' '   7. Pasang ulang dari nol' 'White'
    Say '   8. Change port' '   8. Ganti port' 'White'
    Say '   9. Wiring to the flight controller' '   9. Wiring ke flight controller' 'White'
    Say '   A. About and sources' '   A. Tentang dan sumber' 'White'
    Say '   L. Ganti ke Bahasa Indonesia' '   L. Switch to English' 'White'
    Say '   0. Exit' '   0. Keluar' 'White'
    Say ''
    $choice = Read-Host (L '  Choose' '  Pilih')
    if ($null -eq $choice) { return }
    try {
        switch ($choice.Trim()) {
            '1' { Install-Firmware $false }
            '2' { Set-Phrase }
            '3' { Show-Monitor }
            '4' { Show-Status }
            '5' { Switch-Telemetry }
            '6' { Clear-Binding }
            '7' { Install-Firmware $true }
            '8' { [void](Select-Port $true) }
            '9' { Show-Wiring }
            'L' { Switch-Language }
            'A' { Show-About }
            '0' { return }
        }
    } catch { Bad $_.Exception.Message }
}
