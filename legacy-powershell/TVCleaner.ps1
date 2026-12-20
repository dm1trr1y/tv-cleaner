#Requires -Version 5.1
# TV Cleaner — очистка Google TV на Xiaomi TV A Pro через ADB.
# Ничего не трогает в главном экране (лаунчере) — это главный урок первого запуска.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$script:Root      = $PSScriptRoot
$script:ToolsDir  = Join-Path $Root 'platform-tools'
$script:Adb       = Join-Path $ToolsDir 'adb.exe'
$script:DataDir   = Join-Path $Root 'data'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
$script:LogFile   = Join-Path $DataDir ('log_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
$script:Settings  = Join-Path $DataDir 'settings.json'
$script:Target    = $null      # "ip:port" подключённого ТВ
$script:Installed = New-Object 'System.Collections.Generic.HashSet[string]'
$script:ThirdParty= New-Object 'System.Collections.Generic.HashSet[string]'
$script:Disabled  = New-Object 'System.Collections.Generic.HashSet[string]'
$script:Serial    = 'unknown'
$script:Before    = $null
$script:Syncing   = $false

# ---------------------------------------------------------------------------
# Пакеты, которые программа не тронет НИКОГДА, даже если их кто-то добавит в группы.
# Без них пропадает главный экран, Google Play, пульт, настройки и т.д.
# ---------------------------------------------------------------------------
$script:ProtectedExact = @(
  'com.google.android.apps.tv.launcherx','com.google.android.tungsten.setupwraith',
  'com.android.vending','com.google.android.gms','com.google.android.gsf',
  'com.google.android.katniss','com.google.android.tv.remote.service',
  'com.google.android.apps.mediashell','com.google.android.youtube.tv',
  'com.android.systemui','com.android.tv.settings','com.android.shell',
  'com.mi.bluetooth','com.xiaomi.tvqs.overseas.y24','mitv.service','com.mitv.livetv',
  'com.mediatek.tis','com.mediatek.tv.agent','com.mitv.setup','com.mitv.upgrader',
  'com.xiaomi.mitv.updateservice','com.mediatek.tv.systemupdater','com.android.bluetooth',
  'com.google.android.packageinstaller','com.google.android.permissioncontroller',
  'com.google.android.webview','com.google.android.inputmethod.latin','com.android.providers.tv'
)
$script:ProtectedRegex = 'launcher|setupwraith|settings|systemui|inputmethod|permissioncontroller|packageinstaller|providers\.|bluetooth|tvqs|vending|\.gms$|\.gsf$|katniss|webview'

function PkgId([string]$s)    { return $s.Split('|')[0] }
function PkgLabel([string]$s) { return $s.Split('|')[1] }

function Test-Protected([string]$p) {
  return ($ProtectedExact -contains $p) -or ($p -match $ProtectedRegex)
}

# ---------------------------------------------------------------------------
# Группы. Default = включена ли галочка по умолчанию.
# ---------------------------------------------------------------------------
$script:Groups = @(
  @{ Name='Реклама и рекомендации Xiaomi'; Default=$true
     Desc='Xiaomi TV+, Mi Channel, вкладка и ряды Xiaomi на главном экране. Безопасно.'
     Pkgs=@('com.mitv.tvhome.mitvplus|Xiaomi TV+','com.mitv.tvhome.michannel|Mi Channel',
            'com.mitv.tvhome.oemtab|Вкладка Xiaomi на главном экране','com.mitv.tvhome.atv|Интеграция Xiaomi в главный экран') },
  @{ Name='Телеметрия Xiaomi'; Default=$true
     Desc='Сбор статистики и аналитики. На работу ТВ не влияет.'
     Pkgs=@('com.miui.tv.analytics|Аналитика MIUI TV','com.xiaomi.statistic|Статистика Xiaomi') },
  @{ Name='Прочие сервисы Xiaomi'; Default=$true
     Desc='Демо-режим магазина, инструкция, сценарии, Mi Connect, юр. тексты, «TV Manager».'
     Pkgs=@('com.xiaomi.floatingframe|Демо-режим для магазинов','com.xiaomi.mitv.manualhelp|Электронная инструкция',
            'com.xiaomi.mitv.scenemode|Режимы-сценарии','com.xiaomi.mi_connect_service|Mi Connect',
            'com.xiaomo.tv.milegal|Юридическая информация','com.xiaomi.mitv.tvmanager|TV Manager (очистка)') },
  @{ Name='Медиа Xiaomi (флешки, галерея, музыка)'; Default=$false
     Desc='ВНИМАНИЕ: без «Медиа-проводника» фильмы и фото с флешки не откроются, пока не поставите VLC из Google Play.'
     Pkgs=@('com.xiaomi.mitv.mediaexplorer|Медиа-проводник (флешки)','com.mitv.gallery|Галерея','com.xiaomi.mimusic2|Музыка Xiaomi') },
  @{ Name='Miracast Xiaomi (повтор экрана с Android)'; Default=$false
     Desc='Повтор экрана телефона по Miracast. Chromecast остаётся и работает.'
     Pkgs=@('com.xiaomi.mitv.smartshare|Повтор экрана','com.xiaomi.wfdsinkhelperservice|Помощник Miracast') },
  @{ Name='AirPlay (iPhone, Mac)'; Default=$false
     Desc='Трансляция с устройств Apple. Если их нет — можно удалить.'
     Pkgs=@('com.mediatek.AirplayAPK|AirPlay','com.mediatek.airplaydaemon|Служба AirPlay','com.mediatek.partner.airplay_sys|Системный AirPlay') },
  @{ Name='Тюнеры и эфирное ТВ'; Default=$false
     Desc='ВНИМАНИЕ: после удаления эфирное/кабельное ТВ (антенна) перестанет работать. HDMI не затрагивается.'
     Pkgs=@('com.mediatek.dtv.tvinput.dvbtuner|Тюнер DVB (эфир/кабель в Европе)','com.mediatek.dtv.tvinput.atsctuner|Тюнер ATSC (США)',
            'com.mediatek.dtv.tvinput.isdbtuner|Тюнер ISDB (Япония)','com.iwedia.tvinput|Тюнер ATSC 3.0','com.mitv.livetv.ci_mediatek|CI-модуль (карты операторов)') },
  @{ Name='Лишнее от Google'; Default=$true
     Desc='Play Игры, YouTube Music, сервис печати, TalkBack (озвучка для незрячих).'
     Pkgs=@('com.google.android.play.games|Google Play Игры','com.google.android.youtube.tvmusic|YouTube Music',
            'com.android.printspooler|Сервис печати','com.google.android.marvin.talkback|TalkBack') },
  @{ Name='Заставка Ambient mode'; Default=$false
     Desc='Заставка Google с фото и погодой. Нагружает систему; вместо неё будет простая заставка.'
     Pkgs=@('com.google.android.apps.tv.dreamx|Ambient mode') },
  @{ Name='Предустановленные приложения'; Default=$false
     Desc='Отметьте только то, чем не пользуетесь. Помеченные «(только из Google Play)» вернуть можно лишь повторной установкой из Google Play.'
     Pkgs=@('com.amazon.amazonvideo.livingroom|Prime Video','com.netflix.ninja|Netflix','com.spotify.tv.android|Spotify',
            'com.megogo.application|Megogo','com.tvp.vodtv.tv|TVP VOD','pl.tvn.player.tv|Player (TVN)',
            'com.tcl.browser|Браузер TCL') }
)

# ---------------------------------------------------------------------------
# Утилиты
# ---------------------------------------------------------------------------
function Write-Log([string]$msg, [switch]$Ui) {
  $line = (Get-Date -Format 'HH:mm:ss') + '  ' + $msg
  try { Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 } catch {}
  if ($Ui -and $script:LogBox) {
    $script:LogBox.AppendText($line + [Environment]::NewLine)
    [System.Windows.Forms.Application]::DoEvents()
  }
}

function Show-Msg([string]$text, [string]$title = 'TV Cleaner', [string]$icon = 'Information', [string]$buttons = 'OK') {
  return [System.Windows.Forms.MessageBox]::Show($text, $title, $buttons, $icon)
}

function Quote-Arg([string]$a) {
  if ($a -eq '') { return '""' }
  if ($a -match '[\s"]') { return '"' + ($a -replace '"','\"') + '"' }
  return $a
}

# Запуск adb с таймаутом, не замораживая окно.
function Invoke-Adb([string[]]$A, [int]$TimeoutSec = 30, [switch]$NoDevice) {
  $all = @()
  if (-not $NoDevice -and $script:Target) { $all += '-s'; $all += $script:Target }
  $all += $A
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $script:Adb
  $psi.Arguments = ($all | ForEach-Object { Quote-Arg $_ }) -join ' '
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
  $psi.StandardErrorEncoding  = [Text.Encoding]::UTF8
  try { $p = [System.Diagnostics.Process]::Start($psi) }
  catch { Write-Log "Не удалось запустить adb: $_"; return [pscustomobject]@{ Code=-2; Out="adb не запускается: $_"; TimedOut=$false } }
  $o = $p.StandardOutput.ReadToEndAsync()
  $e = $p.StandardError.ReadToEndAsync()
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while (-not $p.HasExited) {
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 40
    if ($sw.Elapsed.TotalSeconds -gt $TimeoutSec) {
      try { $p.Kill() } catch {}
      Write-Log "TIMEOUT: adb $($psi.Arguments)"
      return [pscustomobject]@{ Code=-1; Out='timeout'; TimedOut=$true }
    }
  }
  $p.WaitForExit()
  $out = ($o.Result + "`n" + $e.Result).Trim()
  $short = if ($out.Length -gt 300) { $out.Substring(0,300) + '…' } else { $out }
  Write-Log "adb $($psi.Arguments) -> [$($p.ExitCode)] $short"
  return [pscustomobject]@{ Code=$p.ExitCode; Out=$out; TimedOut=$false }
}

function Invoke-Sh([string]$cmd, [int]$TimeoutSec = 30) { return Invoke-Adb @('shell', $cmd) $TimeoutSec }

function Test-Alive {
  if (-not $script:Target) { return $false }
  $r = Invoke-Adb @('get-state') 8
  return ($r.Out -match '^device')
}

function Set-Busy([bool]$busy) {
  foreach ($c in $script:BusyControls) { $c.Enabled = -not $busy }
  $script:Form.Cursor = if ($busy) { [System.Windows.Forms.Cursors]::WaitCursor } else { [System.Windows.Forms.Cursors]::Default }
  [System.Windows.Forms.Application]::DoEvents()
}

function Set-Status([string]$t, [string]$color = 'Black') {
  $script:StatusLbl.Text = $t
  $script:StatusLbl.ForeColor = [System.Drawing.Color]::FromName($color)
  [System.Windows.Forms.Application]::DoEvents()
}

function Save-Settings {
  try { @{ ip = $script:IpBox.Text; port = $script:PortBox.Text } | ConvertTo-Json | Set-Content -LiteralPath $Settings -Encoding UTF8 } catch {}
}

# ---------------------------------------------------------------------------
# ADB: поиск / скачивание
# ---------------------------------------------------------------------------
function Ensure-Adb {
  if (Test-Path -LiteralPath $script:Adb) { return $true }
  $sys = Get-Command adb.exe -ErrorAction SilentlyContinue
  if ($sys) { $script:Adb = $sys.Source; Write-Log "Использую adb из системы: $($script:Adb)" -Ui; return $true }

  $ans = Show-Msg ("Для работы нужен ADB (официальный инструмент Google, ~7 МБ).`n`nСкачать его сейчас с dl.google.com?") 'Нужен ADB' 'Question' 'YesNo'
  if ($ans -ne 'Yes') { return $false }
  Set-Status 'Скачиваю ADB...' 'DarkBlue'
  $zip = Join-Path $Root 'platform-tools.zip'
  try {
    Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing
    Expand-Archive -LiteralPath $zip -DestinationPath $Root -Force
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
  } catch {
    Write-Log "Ошибка скачивания ADB: $_" -Ui
    Show-Msg ("Не удалось скачать ADB:`n$_`n`nСкачайте вручную:`nhttps://dl.google.com/android/repository/platform-tools-latest-windows.zip`nи распакуйте папку platform-tools рядом с программой.") 'Ошибка' 'Error' | Out-Null
    return $false
  }
  if (-not (Test-Path -LiteralPath $script:Adb)) { Show-Msg 'Архив скачан, но adb.exe не найден.' 'Ошибка' 'Error' | Out-Null; return $false }
  Write-Log 'ADB скачан.' -Ui
  return $true
}

# ---------------------------------------------------------------------------
# Подключение
# ---------------------------------------------------------------------------
function Find-Tv {
  if (-not (Ensure-Adb)) { return }
  Set-Busy $true
  try {
    Set-Status 'Ищу телевизор в сети (до 10 сек)...' 'DarkBlue'
    Invoke-Adb @('start-server') 30 -NoDevice | Out-Null
    $found = $false
    for ($i = 0; $i -lt 5 -and -not $found; $i++) {
      $r = Invoke-Adb 'mdns|services' 10 -NoDevice
      foreach ($line in ($r.Out -split "`n")) {
        if ($line -match '_adb-tls-connect\S*\s+(\d+\.\d+\.\d+\.\d+):(\d+)') {
          $script:IpBox.Text = $Matches[1]; $script:PortBox.Text = $Matches[2]; $found = $true
        }
        if ($line -match '_adb-tls-pairing\S*\s+(\d+\.\d+\.\d+\.\d+):(\d+)') {
          $script:IpBox.Text = $Matches[1]; $script:PairPortBox.Text = $Matches[2]; $found = $true
        }
      }
      if (-not $found) { Start-Sleep -Milliseconds 1500 }
    }
    if ($found) { Set-Status 'Нашёл! Проверьте адрес и нажмите «Сопряжение» или «Подключить».' 'DarkGreen' }
    else { Set-Status 'Автопоиск не нашёл ТВ — впишите IP и порты с экрана «Беспроводная отладка».' 'DarkOrange' }
  } finally { Set-Busy $false }
}

function Pair-Tv {
  if (-not (Ensure-Adb)) { return }
  $ip = $script:IpBox.Text.Trim(); $pp = $script:PairPortBox.Text.Trim(); $code = $script:CodeBox.Text.Trim()
  if (-not $ip -or -not $pp -or -not $code) {
    Show-Msg "Для сопряжения нужны IP, порт сопряжения и 6-значный код.`n`nНа ТВ: Для разработчиков → Беспроводная отладка → «Сопряжение устройства с кодом»." | Out-Null
    return
  }
  Set-Busy $true
  try {
    Set-Status 'Сопряжение...' 'DarkBlue'
    $r = Invoke-Adb @('pair', "${ip}:$pp", $code) 30 -NoDevice
    if ($r.Out -match 'Successfully paired') {
      Set-Status 'Сопряжение выполнено. Теперь впишите «Порт подключения» (он другой!) и нажмите «Подключить».' 'DarkGreen'
    } else {
      Set-Status 'Сопряжение не удалось.' 'Red'
      Show-Msg ("Сопряжение не удалось:`n$($r.Out)`n`nЧастые причины:`n• код устарел — откройте окно с кодом на ТВ заново;`n• порт сопряжения ≠ порт подключения;`n• ПК и ТВ в разных сетях (гостевой Wi-Fi, VPN).") 'Ошибка' 'Warning' | Out-Null
    }
  } finally { Set-Busy $false }
}

function Connect-Tv([switch]$Quiet) {
  if (-not (Ensure-Adb)) { return $false }
  $ip = $script:IpBox.Text.Trim(); $port = $script:PortBox.Text.Trim()
  if (-not $port) { $port = '5555' }
  if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { if (-not $Quiet) { Show-Msg 'Введите IP телевизора, например 192.168.0.87' | Out-Null }; return $false }
  $t = "${ip}:$port"
  Invoke-Adb @('start-server') 30 -NoDevice | Out-Null
  Invoke-Adb @('disconnect', $t) 10 -NoDevice | Out-Null
  $r = Invoke-Adb @('connect', $t) 20 -NoDevice
  if ($r.Out -notmatch 'connected to') {
    if (-not $Quiet) {
      Set-Status 'Не удалось подключиться.' 'Red'
      Show-Msg ("Не удалось подключиться к $t`n$($r.Out)`n`nПроверьте:`n• ТВ включён (не в режиме ожидания) и в той же сети;`n• «Беспроводная отладка» включена — после перезагрузки ТВ она часто выключается и порт меняется;`n• если это первый раз — сначала «Сопряжение»;`n• вводите «Порт подключения», а не порт сопряжения.") 'Нет подключения' 'Warning' | Out-Null
    }
    return $false
  }
  $script:Target = $t
  # ждём авторизацию (окно «Разрешить отладку?» на ТВ)
  $ok = $false
  for ($i = 0; $i -lt 30; $i++) {
    $s = Invoke-Adb @('get-state') 8
    if ($s.Out -match '^device') { $ok = $true; break }
    if ($i -eq 0 -and -not $Quiet) { Set-Status 'Подтвердите на ТВ: «Разрешить отладку» → отметьте «Всегда» → ОК' 'DarkOrange' }
    Start-Sleep -Seconds 1
  }
  if (-not $ok) {
    $script:Target = $null
    if (-not $Quiet) { Set-Status 'ТВ не разрешил отладку.' 'Red'; Show-Msg 'Телевизор не подтвердил подключение. Нажмите «Подключить» ещё раз и подтвердите запрос на экране ТВ.' | Out-Null }
    return $false
  }
  Save-Settings
  return $true
}

function Get-MemAvailMB {
  $r = Invoke-Sh 'cat /proc/meminfo' 10
  if ($r.Out -match 'MemAvailable:\s+(\d+)') { return [math]::Round([int64]$Matches[1] / 1024) }
  return $null
}

function Read-Packages {
  $script:Installed.Clear(); $script:ThirdParty.Clear(); $script:Disabled.Clear()
  foreach ($l in ((Invoke-Sh 'pm list packages --user 0' 30).Out -split "`n")) { if ($l -match '^package:(\S+)') { [void]$script:Installed.Add($Matches[1]) } }
  foreach ($l in ((Invoke-Sh 'pm list packages -3 --user 0' 30).Out -split "`n")) { if ($l -match '^package:(\S+)') { [void]$script:ThirdParty.Add($Matches[1]) } }
  foreach ($l in ((Invoke-Sh 'pm list packages -d --user 0' 30).Out -split "`n")) { if ($l -match '^package:(\S+)') { [void]$script:Disabled.Add($Matches[1]) } }
}

function Do-Connect {
  Set-Busy $true
  try {
    Set-Status 'Подключаюсь...' 'DarkBlue'
    if (-not (Connect-Tv)) { return }
    $model = (Invoke-Sh 'getprop ro.product.model' 10).Out
    $ver   = (Invoke-Sh 'getprop ro.build.version.release' 10).Out
    $ser   = (Invoke-Sh 'getprop ro.serialno' 10).Out
    if ($ser) { $script:Serial = ($ser -replace '[^\w-]','') }
    $mem   = Get-MemAvailMB
    Read-Packages
    $script:Before = @{ Mem = $mem; Count = $script:Installed.Count; Time = Get-Date }
    Write-Log "ТВ: $model, Android $ver, свободно ОЗУ ~$mem МБ, пакетов $($script:Installed.Count)" -Ui
    if ($script:Installed.Count -lt 20) {
      Set-Status 'Подключено, но список приложений не прочитался.' 'Red'
      Show-Msg 'Список приложений получить не удалось. Переподключитесь и попробуйте снова.' 'Ошибка' 'Warning' | Out-Null
      $script:Target = $null
      return
    }
    if ($model -notmatch '^MiTV') {
      Show-Msg ("Модель ТВ: «$model».`nПрограмма делалась для Xiaomi TV A Pro (Google TV). На другом ТВ будут показаны только найденные приложения, но будьте внимательнее с галочками.") 'Другая модель' 'Warning' | Out-Null
    }
    Fill-Tree
    Set-Status "Подключено: $model (Android $ver), свободно ОЗУ ≈ $mem МБ" 'DarkGreen'
  } finally { Set-Busy $false }
}

# ---------------------------------------------------------------------------
# Дерево с галочками
# ---------------------------------------------------------------------------
function Fill-Tree {
  $tv = $script:Tree
  $tv.BeginUpdate(); $tv.Nodes.Clear()
  $script:Syncing = $true
  foreach ($g in $script:Groups) {
    $present = @($g.Pkgs | Where-Object { $script:Installed.Contains((PkgId $_)) -and -not (Test-Protected (PkgId $_)) })
    if ($present.Count -eq 0) { continue }
    $gn = New-Object System.Windows.Forms.TreeNode ($g.Name + "  ($($present.Count))")
    $gn.Tag = @{ Kind='group'; Desc=$g.Desc }
    $gn.ToolTipText = $g.Desc
    foreach ($p in $present) {
      $label = (PkgLabel $p)
      if ($script:ThirdParty.Contains((PkgId $p))) { $label += '  (вернуть только из Google Play)' }
      if ($script:Disabled.Contains((PkgId $p)))   { $label += '  [уже отключено]' }
      $n = New-Object System.Windows.Forms.TreeNode ($label + '   — ' + (PkgId $p))
      $n.Tag = @{ Kind='pkg'; Id=(PkgId $p); Desc=$g.Desc }
      $n.Checked = [bool]$g.Default
      # Prime Video удаляем по умолчанию даже в «Предустановленных»
      if ((PkgId $p) -eq 'com.amazon.amazonvideo.livingroom') { $n.Checked = $true }
      [void]$gn.Nodes.Add($n)
    }
    $gn.Checked = (@($gn.Nodes | Where-Object { -not $_.Checked }).Count -eq 0)
    [void]$tv.Nodes.Add($gn)
  }
  $script:Syncing = $false
  $tv.ExpandAll(); $tv.EndUpdate()
  if ($tv.Nodes.Count -gt 0) { $tv.Nodes[0].EnsureVisible() }
}

function Get-CheckedPkgs {
  $list = @()
  foreach ($g in $script:Tree.Nodes) { foreach ($n in $g.Nodes) { if ($n.Checked -and $n.Tag.Kind -eq 'pkg') { $list += $n.Tag.Id } } }
  return $list
}

# ---------------------------------------------------------------------------
# Очистка
# ---------------------------------------------------------------------------
function Ensure-Connected {
  if (Test-Alive) { return $true }
  Write-Log 'Связь потеряна, переподключаюсь...' -Ui
  if (Connect-Tv -Quiet) { return $true }
  return $false
}

function Do-Clean {
  if (-not $script:Target) { Show-Msg 'Сначала подключитесь к телевизору (шаг 1).' | Out-Null; return }
  $pkgs = @(Get-CheckedPkgs | Where-Object { -not (Test-Protected $_) })
  if ($pkgs.Count -eq 0 -and -not $script:AnimChk.Checked -and -not $script:BroChk.Checked) { Show-Msg 'Ничего не отмечено.' | Out-Null; return }
  $q = "Будет удалено приложений: $($pkgs.Count).`n"
  if ($script:AnimChk.Checked) { $q += "Анимации будут ускорены в 2 раза.`n" }
  $q += "`nГлавный экран, Google Play, YouTube, Chromecast, голосовой поиск, пульт и настройки программа не трогает.`nВсё удалённое можно вернуть кнопкой «Вернуть всё».`n`nПродолжить?"
  if ((Show-Msg $q 'Подтверждение' 'Question' 'YesNo') -ne 'Yes') { return }

  Set-Busy $true
  try {
    if (-not (Ensure-Connected)) { Show-Msg 'Нет связи с ТВ. Подключитесь заново.' | Out-Null; return }
    if (-not $script:Before) { $script:Before = @{ Mem = (Get-MemAvailMB); Count = $script:Installed.Count; Time = Get-Date } }

    $backupFile = Join-Path $DataDir ("backup_{0}_{1}.json" -f $script:Serial, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $results = New-Object System.Collections.ArrayList
    $stats = @{ removed=0; disabled=0; skipped=0; failed=0 }
    $script:Progress.Maximum = [math]::Max(1, $pkgs.Count); $script:Progress.Value = 0
    $aborted = $false

    foreach ($p in $pkgs) {
      Set-Status "Удаляю $p ..." 'DarkBlue'
      $r = Invoke-Sh "pm uninstall --user 0 $p" 40
      if ($r.TimedOut -or $r.Out -match 'device offline|device .* not found|no devices|closed|error: ') {
        if (Ensure-Connected) { $r = Invoke-Sh "pm uninstall --user 0 $p" 40 }
        else { $aborted = $true; break }
      }
      $method = ''
      if ($r.Out -match 'Success') { $method = 'uninstalled'; $stats.removed++ }
      elseif ($r.Out -match 'not installed') { $method = 'skipped'; $stats.skipped++ }
      else {
        $d = Invoke-Sh "pm disable-user --user 0 $p" 30
        if ($d.Out -match 'disabled') { $method = 'disabled'; $stats.disabled++ }
        else { $method = 'failed'; $stats.failed++ }
      }
      [void]$results.Add(@{ pkg=$p; method=$method; out=$r.Out })
      Write-Log "$p → $method" -Ui
      try { @{ serial=$script:Serial; time=(Get-Date).ToString('s'); items=$results } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $backupFile -Encoding UTF8 } catch {}
      $script:Progress.Value = [math]::Min($script:Progress.Maximum, $script:Progress.Value + 1)
    }

    if ($aborted) {
      Set-Status 'Связь с ТВ потеряна — процесс остановлен.' 'Red'
      Show-Msg ("Связь с телевизором пропала. Сделано: удалено $($stats.removed), отключено $($stats.disabled).`n`nЭто безопасно: ничего не повреждено. Подключитесь заново и нажмите «Очистить» ещё раз — уже удалённое будет пропущено.") 'Остановлено' 'Warning' | Out-Null
      return
    }

    if ($script:AnimChk.Checked) {
      Set-Status 'Ускоряю анимации...' 'DarkBlue'
      foreach ($k in 'window_animation_scale','transition_animation_scale','animator_duration_scale') { Invoke-Sh "settings put global $k 0.5" 10 | Out-Null }
      Write-Log 'Анимации: 0.5x' -Ui
    }

    if ($script:BroChk.Checked) {
      if (-not $script:Installed.Contains('com.phlox.tvwebbrowser')) {
        Invoke-Sh 'am start -a android.intent.action.VIEW -d market://details?id=com.phlox.tvwebbrowser' 15 | Out-Null
        Write-Log 'Открыл на ТВ страницу TV Bro в Google Play.' -Ui
      }
    }

    Set-Status 'Считаю результат...' 'DarkBlue'
    Start-Sleep -Seconds 3
    $after = Get-MemAvailMB
    Read-Packages
    Fill-Tree

    $memLine = if ($script:Before.Mem -and $after) { "Свободная ОЗУ: было ≈ $($script:Before.Mem) МБ → стало ≈ $after МБ (точнее — после перезагрузки ТВ)" } else { 'Свободную ОЗУ измерить не удалось.' }
    $rep = @"
Готово!

Удалено: $($stats.removed)
Отключено (не удалялось): $($stats.disabled)
Уже не было: $($stats.skipped)
Не получилось: $($stats.failed)
Приложений: было $($script:Before.Count) → стало $($script:Installed.Count)
$memLine

Что сделать на ТВ пультом (по желанию, но очень помогает):
Настройки → Аккаунты и вход → ваш аккаунт → «Только приложения».
Рекомендации и реклама на главном экране исчезнут, Google Play останется.

Резервная копия списка: $([IO.Path]::GetFileName($backupFile))
"@
    Write-Log ($rep -replace "`r?`n",' | ')
    Set-Status 'Готово.' 'DarkGreen'
    Show-Msg $rep 'Результат' | Out-Null
  } finally { Set-Busy $false }
}

# ---------------------------------------------------------------------------
# Восстановление
# ---------------------------------------------------------------------------
function Do-Restore {
  if (-not $script:Target) { Show-Msg 'Сначала подключитесь к телевизору (шаг 1).' | Out-Null; return }
  if ((Show-Msg "Вернуть все приложения, которые эта программа умеет удалять, и обычную скорость анимаций?" 'Вернуть всё' 'Question' 'YesNo') -ne 'Yes') { return }
  Set-Busy $true
  try {
    if (-not (Ensure-Connected)) { Show-Msg 'Нет связи с ТВ. Подключитесь заново.' | Out-Null; return }
    Read-Packages
    $all = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($g in $script:Groups) { foreach ($p in $g.Pkgs) { [void]$all.Add((PkgId $p)) } }
    foreach ($f in (Get-ChildItem -LiteralPath $DataDir -Filter 'backup_*.json' -ErrorAction SilentlyContinue)) {
      try { foreach ($it in (Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).items) { [void]$all.Add([string]$it.pkg) } } catch {}
    }
    $todo = @($all | Where-Object { -not $script:Installed.Contains($_) -or $script:Disabled.Contains($_) })
    $script:Progress.Maximum = [math]::Max(1, $todo.Count); $script:Progress.Value = 0
    $ok = 0; $play = @()
    foreach ($p in $todo) {
      Set-Status "Возвращаю $p ..." 'DarkBlue'
      if ($script:Disabled.Contains($p)) {
        $r = Invoke-Sh "pm enable $p" 20
        if ($r.Out -match 'enabled') { $ok++ }
      } else {
        $r = Invoke-Sh "cmd package install-existing --user 0 $p" 40
        if ($r.Out -match 'installed for user') { $ok++ } else { $play += $p }
      }
      Write-Log "$p ← $($r.Out)" -Ui
      $script:Progress.Value = [math]::Min($script:Progress.Maximum, $script:Progress.Value + 1)
    }
    foreach ($k in 'window_animation_scale','transition_animation_scale','animator_duration_scale') { Invoke-Sh "settings put global $k 1" 10 | Out-Null }
    Read-Packages; Fill-Tree
    $msg = "Возвращено: $ok. Анимации — обычные."
    # play: пакеты, которых на этом ТВ не было изначально, тоже сюда попадут — это нормально.
    $playKnown = @($play | Where-Object { $_ -in @('com.netflix.ninja','com.spotify.tv.android','com.megogo.application','com.tvp.vodtv.tv','pl.tvn.player.tv','com.tcl.browser','com.mitv.tvhome.atv','com.mitv.tvhome.mitvplus','com.mitv.tvhome.michannel','com.mitv.tvhome.oemtab','com.xiaomi.mitv.tvmanager') })
    if ($playKnown.Count -gt 0) { $msg += "`n`nЭти приложения вернуть автоматически нельзя (если они были на ТВ) — установите их из Google Play:`n" + ($playKnown -join "`n") }
    Set-Status 'Восстановление завершено.' 'DarkGreen'
    Show-Msg $msg 'Готово' | Out-Null
  } finally { Set-Busy $false }
}

function Do-Reboot {
  if (-not $script:Target) { Show-Msg 'Сначала подключитесь к телевизору.' | Out-Null; return }
  if ((Show-Msg "Перезагрузить телевизор?`n`nПосле перезагрузки «Беспроводная отладка» обычно выключается и порт меняется — для повторного подключения включите её снова на ТВ." 'Перезагрузка' 'Question' 'YesNo') -ne 'Yes') { return }
  Invoke-Adb @('reboot') 15 | Out-Null
  $script:Target = $null
  Set-Status 'ТВ перезагружается. Для нового подключения включите отладку заново.' 'DarkOrange'
}

function Show-Help {
  Show-Msg @"
ПОДГОТОВКА ТВ (один раз):
1. Настройки → Система → Сведения → 7 раз нажать «Сборка Android TV OS».
2. Настройки → Система → Для разработчиков → включить «Отладка по USB» и «Беспроводная отладка».
3. Открыть «Беспроводная отладка»: там IP:порт для подключения.
   «Сопряжение устройства с кодом» — IP:порт сопряжения и код.
ПК и ТВ должны быть в одной сети (не гостевой Wi-Fi, без VPN).

ЕСЛИ ЧТО-ТО ПОШЛО НЕ ТАК:
• Пропало приложение, которое нужно → «Вернуть всё» или установить из Google Play.
• Не подключается после перезагрузки ТВ → снова включите «Беспроводную отладку», порт новый.
• Чёрный экран / не открываются настройки (эта программа такого не делает, но на всякий случай):
  нажмите кнопку микрофона на пульте и скажите «Открой настройки».
• Совсем ничего не помогает → сброс через Recovery: выньте вилку на 10 сек, зажмите на пульте OK + Назад,
  вставьте вилку, держите до появления меню → Wipe data / Factory reset.

Журнал работы: папка data рядом с программой.
"@ 'Помощь' | Out-Null
}

# ---------------------------------------------------------------------------
# Окно
# ---------------------------------------------------------------------------
$font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$Form = New-Object System.Windows.Forms.Form
$Form.Text = 'TV Cleaner — очистка Google TV (Xiaomi TV A Pro)'
$Form.Size = New-Object System.Drawing.Size(940, 760)
$Form.MinimumSize = New-Object System.Drawing.Size(820, 640)
$Form.StartPosition = 'CenterScreen'
$Form.Font = $font
$script:Form = $Form

function New-Ctl($type, $x, $y, $w, $h, $text = '') {
  $c = New-Object ("System.Windows.Forms.$type")
  $c.Location = New-Object System.Drawing.Point($x, $y)
  $c.Size = New-Object System.Drawing.Size($w, $h)
  if ($text) { $c.Text = $text }
  return $c
}

# --- 1. Подключение
$g1 = New-Ctl 'GroupBox' 12 8 900 132 '1. Подключение к телевизору'
$g1.Anchor = 'Top,Left,Right'
$g1.Controls.Add((New-Ctl 'Label' 12 28 70 22 'IP ТВ:'))
$script:IpBox = New-Ctl 'TextBox' 90 25 130 24
$g1.Controls.Add($IpBox)
$g1.Controls.Add((New-Ctl 'Label' 232 28 130 22 'Порт подключения:'))
$script:PortBox = New-Ctl 'TextBox' 365 25 70 24
$g1.Controls.Add($PortBox)
$g1.Controls.Add((New-Ctl 'Label' 12 62 120 22 'Порт сопряжения:'))
$script:PairPortBox = New-Ctl 'TextBox' 135 59 70 24
$g1.Controls.Add($PairPortBox)
$g1.Controls.Add((New-Ctl 'Label' 215 62 40 22 'Код:'))
$script:CodeBox = New-Ctl 'TextBox' 255 59 90 24
$g1.Controls.Add($CodeBox)
$g1.Controls.Add((New-Ctl 'Label' 355 62 300 22 '(сопряжение нужно только в первый раз)'))
$btnFind = New-Ctl 'Button' 460 22 120 30 'Найти ТВ'
$btnPair = New-Ctl 'Button' 590 22 120 30 'Сопряжение'
$btnConn = New-Ctl 'Button' 720 22 160 30 'Подключить'
$btnConn.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
$g1.Controls.AddRange(@($btnFind, $btnPair, $btnConn))
$script:StatusLbl = New-Ctl 'Label' 12 96 870 26 'Подготовьте ТВ (кнопка «Помощь»), затем «Найти ТВ» или впишите IP и порт вручную.'
$StatusLbl.Anchor = 'Top,Left,Right'
$g1.Controls.Add($StatusLbl)
$Form.Controls.Add($g1)

# --- 2. Что удалить
$g2 = New-Ctl 'GroupBox' 12 146 900 380 '2. Что удалить (наведите на группу — появится описание)'
$g2.Anchor = 'Top,Bottom,Left,Right'
$script:Tree = New-Ctl 'TreeView' 12 24 876 300
$Tree.CheckBoxes = $true
$Tree.ShowNodeToolTips = $true
$Tree.Anchor = 'Top,Bottom,Left,Right'
$g2.Controls.Add($Tree)
$script:DescLbl = New-Ctl 'Label' 12 330 876 44 'Список появится после подключения. Показываются только приложения, которые реально есть на этом ТВ.'
$DescLbl.Anchor = 'Bottom,Left,Right'
$DescLbl.ForeColor = [System.Drawing.Color]::DimGray
$g2.Controls.Add($DescLbl)
$Form.Controls.Add($g2)

$Tree.Add_AfterCheck({
  param($s, $e)
  if ($script:Syncing) { return }
  $script:Syncing = $true
  try {
    $n = $e.Node
    if ($n.Tag.Kind -eq 'group') { foreach ($c in $n.Nodes) { $c.Checked = $n.Checked } }
    elseif ($n.Parent) { $n.Parent.Checked = (@($n.Parent.Nodes | Where-Object { -not $_.Checked }).Count -eq 0) }
  } finally { $script:Syncing = $false }
})
$Tree.Add_AfterSelect({ param($s, $e) if ($e.Node.Tag) { $script:DescLbl.Text = $e.Node.Tag.Desc } })

# --- 3. Действия
$g3 = New-Ctl 'GroupBox' 12 532 900 80 '3. Действия'
$g3.Anchor = 'Bottom,Left,Right'
$script:AnimChk = New-Ctl 'CheckBox' 12 22 230 24 'Ускорить анимации (0.5x)'
$AnimChk.Checked = $true
$script:BroChk = New-Ctl 'CheckBox' 12 48 330 24 'Открыть на ТВ браузер TV Bro в Google Play'
$BroChk.Checked = $true
$btnClean   = New-Ctl 'Button' 360 24 160 40 'Очистить'
$btnClean.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$btnRestore = New-Ctl 'Button' 530 24 130 40 'Вернуть всё'
$btnReboot  = New-Ctl 'Button' 670 24 110 40 'Перезагрузить ТВ'
$btnHelp    = New-Ctl 'Button' 790 24 98 40 'Помощь'
$g3.Controls.AddRange(@($AnimChk, $BroChk, $btnClean, $btnRestore, $btnReboot, $btnHelp))
$Form.Controls.Add($g3)

$script:Progress = New-Ctl 'ProgressBar' 12 618 900 16
$Progress.Anchor = 'Bottom,Left,Right'
$Form.Controls.Add($Progress)
$script:LogBox = New-Ctl 'TextBox' 12 638 900 72
$LogBox.Multiline = $true; $LogBox.ReadOnly = $true; $LogBox.ScrollBars = 'Vertical'
$LogBox.Anchor = 'Bottom,Left,Right'
$LogBox.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$Form.Controls.Add($LogBox)

$script:BusyControls = @($btnFind, $btnPair, $btnConn, $btnClean, $btnRestore, $btnReboot, $Tree)

function Safe([scriptblock]$sb) {
  try { & $sb }
  catch {
    Write-Log "ОШИБКА: $_ `n$($_.ScriptStackTrace)" -Ui
    Set-Busy $false
    Show-Msg ("Произошла ошибка:`n$_`n`nПодробности — в журнале (папка data). Ничего страшного: можно повторить действие.") 'Ошибка' 'Error' | Out-Null
  }
}

$btnFind.Add_Click({ Safe { Find-Tv } })
$btnPair.Add_Click({ Safe { Pair-Tv } })
$btnConn.Add_Click({ Safe { Do-Connect } })
$btnClean.Add_Click({ Safe { Do-Clean } })
$btnRestore.Add_Click({ Safe { Do-Restore } })
$btnReboot.Add_Click({ Safe { Do-Reboot } })
$btnHelp.Add_Click({ Safe { Show-Help } })

# сохранённые настройки
try {
  if (Test-Path -LiteralPath $Settings) {
    $st = Get-Content -LiteralPath $Settings -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($st.ip) { $IpBox.Text = $st.ip }
    if ($st.port) { $PortBox.Text = $st.port }
  }
} catch {}

$Form.Add_FormClosing({ try { if ($script:Target) { Invoke-Adb @('disconnect', $script:Target) 5 -NoDevice | Out-Null } } catch {} })

Write-Log "Старт. Папка: $Root"
[void]$Form.ShowDialog()
