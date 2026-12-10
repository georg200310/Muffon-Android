param()

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot
$LogFile = Join-Path $ProjectRoot 'build-android.log'

if (Test-Path $LogFile) { Remove-Item $LogFile -Force }

function Write-LogLine([string]$Message) {
  Write-Host $Message
  Add-Content -Path $LogFile -Value $Message -Encoding UTF8
}

function Invoke-LoggedCommand {
  param(
    [Parameter(Mandatory=$true)][string]$Label,
    [Parameter(Mandatory=$true)][string]$Program,
    [string[]]$Arguments = @()
  )

  Write-LogLine ''
  Write-LogLine ('=' * 68)
  Write-LogLine ("START: " + $Label)
  Write-LogLine ('COMMAND: ' + $Program + ' ' + ($Arguments -join ' '))
  Write-LogLine ('=' * 68)

  $global:LASTEXITCODE = 0
  & $Program @Arguments 2>&1 | ForEach-Object {
    $line = $_.ToString()
    Write-Host $line
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
  }
  $exitCode = $LASTEXITCODE

  Write-LogLine ("END: " + $Label + " (Exit-Code: " + $exitCode + ")")
  if ($exitCode -ne 0) {
    throw ("Der Schritt '" + $Label + "' ist mit Exit-Code " + $exitCode + " fehlgeschlagen. Vollstaendiges Protokoll: " + $LogFile)
  }
}


function Get-JavaMajorVersion([string]$JavaHome) {
  if ([string]::IsNullOrWhiteSpace($JavaHome)) { return $null }
  $javaExe = Join-Path $JavaHome 'bin\java.exe'
  if (-not (Test-Path $javaExe)) { return $null }
  try {
    $versionText = (& $javaExe -version 2>&1 | Out-String)
    if ($versionText -match 'version\s+"(?:1\.)?(\d+)') { return [int]$Matches[1] }
    if ($versionText -match '(?:openjdk|java)\s+(\d+)') { return [int]$Matches[1] }
  } catch { }
  return $null
}

function Add-JavaCandidate([System.Collections.Generic.List[string]]$Candidates, [string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) { return }
  $normalized = [Environment]::ExpandEnvironmentVariables($Path.Trim().Trim('"'))
  if (Test-Path (Join-Path $normalized 'bin\java.exe')) {
    if (-not $Candidates.Contains($normalized)) { $Candidates.Add($normalized) }
  }
}

function Set-AndroidJdk21 {
  $candidates = [System.Collections.Generic.List[string]]::new()

  # Honor an explicit Android Studio/Gradle JDK setting when it points to JDK 21.
  foreach ($envName in @('STUDIO_JDK', 'JDK_HOME', 'JAVA_HOME')) {
    Add-JavaCandidate $candidates ([Environment]::GetEnvironmentVariable($envName))
  }

  # Android Studio's bundled JetBrains Runtime is the preferred option.
  $fixedLocations = @(
    (Join-Path $env:ProgramFiles 'Android\Android Studio\jbr'),
    (Join-Path $env:ProgramFiles 'Android\Android Studio Preview\jbr'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Android Studio\jbr'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Android Studio Preview\jbr')
  )
  foreach ($path in $fixedLocations) { Add-JavaCandidate $candidates $path }

  # Android Studio installed through JetBrains Toolbox.
  $toolboxPatterns = @(
    (Join-Path $env:LOCALAPPDATA 'JetBrains\Toolbox\apps\AndroidStudio\*\*\jbr'),
    (Join-Path $env:LOCALAPPDATA 'JetBrains\Toolbox\apps\AndroidStudio\*\jbr'),
    (Join-Path $env:ProgramFiles 'JetBrains\Toolbox\apps\AndroidStudio\*\*\jbr')
  )
  foreach ($pattern in $toolboxPatterns) {
    Get-ChildItem -Path $pattern -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      Add-JavaCandidate $candidates $_.FullName
    }
  }

  # Common standalone JDK 21 installation locations.
  $jdkPatterns = @(
    (Join-Path $env:ProgramFiles 'Eclipse Adoptium\jdk-21*'),
    (Join-Path $env:ProgramFiles 'Java\jdk-21*'),
    (Join-Path $env:ProgramFiles 'Microsoft\jdk-21*'),
    (Join-Path $env:ProgramFiles 'Amazon Corretto\jdk21*'),
    (Join-Path $env:ProgramFiles 'Zulu\zulu-21*'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Eclipse Adoptium\jdk-21*')
  )
  foreach ($pattern in $jdkPatterns) {
    Get-ChildItem -Path $pattern -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      Add-JavaCandidate $candidates $_.FullName
    }
  }

  foreach ($candidate in $candidates) {
    $major = Get-JavaMajorVersion $candidate
    if ($major -eq 21) {
      $env:JAVA_HOME = $candidate
      $env:Path = (Join-Path $candidate 'bin') + ';' + $env:Path
      Write-LogLine ('Verwende JDK 21: ' + $candidate)
      $javaExe = Join-Path $candidate 'bin\java.exe'
      $versionText = (& $javaExe -version 2>&1 | Out-String).Trim()
      Write-LogLine $versionText
      return
    }
  }

  $seen = @()
  foreach ($candidate in $candidates) {
    $major = Get-JavaMajorVersion $candidate
    $seen += ($candidate + ' (Java ' + $(if ($major) { $major } else { 'unbekannt' }) + ')')
  }
  $details = if ($seen.Count -gt 0) { ($seen -join '; ') } else { 'Kein JDK gefunden.' }
  throw @"
Fuer Capacitor 8 wird fuer diesen Build JDK 21 empfohlen/benoetigt. Das aktuell von deinem PC verwendete Java ist nicht kompatibel (bei deinem vorherigen Fehler war es Java 26).
Gefundene JDKs: $details
Installiere/aktualisiere Android Studio (es bringt ein passendes JDK mit) oder waehle in Android Studio unter File > Settings > Build, Execution, Deployment > Build Tools > Gradle > Gradle JDK das eingebettete JDK 21. Starte danach build-android.bat erneut.
"@
}

function Stop-Build([string]$Message) {
  Write-LogLine ''
  Write-LogLine '!!!!!!!!!!!!!!!! BUILD FEHLGESCHLAGEN !!!!!!!!!!!!!!!!'
  Write-LogLine $Message
  Write-LogLine ("Protokoll: " + $LogFile)
  Write-LogLine 'Bitte sende die Datei build-android.log im Chat.'
  exit 1
}

try {
  Write-LogLine 'MUFFON ANDROID 2.5.0 - BUILD-DIAGNOSE'
  Write-LogLine ('Projektordner: ' + $ProjectRoot)
  Write-LogLine ('Datum: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))

  $node = Get-Command 'node.exe' -ErrorAction SilentlyContinue
  if (-not $node) { throw 'Node.js wurde nicht gefunden. Installiere Node.js 22 LTS oder neuer und starte Windows neu.' }
  Invoke-LoggedCommand -Label 'Node.js Version' -Program $node.Source -Arguments @('--version')

  $corepack = Get-Command 'corepack.cmd' -ErrorAction SilentlyContinue
  if (-not $corepack) {
    $npm = Get-Command 'npm.cmd' -ErrorAction SilentlyContinue
    if (-not $npm) { throw 'Corepack und npm wurden nicht gefunden. Bitte Node.js erneut installieren und CMD neu oeffnen.' }
    Invoke-LoggedCommand -Label 'Corepack installieren' -Program $npm.Source -Arguments @('install','-g','corepack@latest')
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if ($env:APPDATA) { $env:Path = (Join-Path $env:APPDATA 'npm') + ';' + $env:Path }
    $corepack = Get-Command 'corepack.cmd' -ErrorAction SilentlyContinue
    if (-not $corepack) { throw 'Corepack wurde installiert, ist aber noch nicht im PATH. Windows neu starten und erneut versuchen.' }
  }

  Invoke-LoggedCommand -Label 'pnpm 12.15.0 vorbereiten' -Program $corepack.Source -Arguments @('prepare','pnpm@12.15.0','--activate')
  Invoke-LoggedCommand -Label 'pnpm Version pruefen' -Program $corepack.Source -Arguments @('pnpm','--version')

  if (-not (Test-Path '.env')) {
    if (Test-Path '.env.example') {
      Copy-Item '.env.example' '.env'
      Write-LogLine '.env wurde aus .env.example erstellt.'
    } else {
      Write-LogLine 'HINWEIS: .env.example fehlt; Build wird trotzdem fortgesetzt.'
    }
  }

  if (Test-Path 'capacitor.config.ts') {
    throw 'Es wurde capacitor.config.ts gefunden. Diese Version muss capacitor.config.json verwenden. Entferne die alte .ts-Datei aus diesem Projektordner.'
  }
  if (-not (Test-Path 'capacitor.config.json')) {
    throw 'capacitor.config.json fehlt. Bitte das komplette Muffon-Android-Projekt neu entpacken.'
  }

  Write-LogLine ''
  Write-LogLine '[1/4] Installiere Projektabhaengigkeiten...'
  Invoke-LoggedCommand -Label 'pnpm install' -Program $corepack.Source -Arguments @('pnpm','install','--no-frozen-lockfile')

  Write-LogLine ''
  Write-LogLine '[2/4] Pruefe/erzeuge Android-Projekt...'
  if (-not (Test-Path 'android\gradlew.bat')) {
    if (Test-Path 'android') {
      throw 'Der Ordner android existiert, aber android\gradlew.bat fehlt. Benenne den unvollstaendigen Ordner android in android-alt um und starte den Build erneut.'
    }
    Invoke-LoggedCommand -Label 'Capacitor Android-Projekt erzeugen' -Program $corepack.Source -Arguments @('pnpm','exec','cap','add','android')
  } else {
    Write-LogLine 'Vorhandenes Android-Projekt wird weiterverwendet.'
  }

  Write-LogLine ''
  Write-LogLine '[3/4] Baue Muffon Vue und synchronisiere Capacitor...'
  Invoke-LoggedCommand -Label 'Vite Produktionsbuild' -Program $corepack.Source -Arguments @('pnpm','run','build:vue')
  Invoke-LoggedCommand -Label 'Capacitor Android Sync' -Program $corepack.Source -Arguments @('pnpm','exec','cap','sync','android')

  Write-LogLine ''
  Write-LogLine '[4/4] Waehle kompatibles Java und erstelle Debug-APK mit Gradle...'
  Set-AndroidJdk21
  $gradle = Join-Path $ProjectRoot 'android\gradlew.bat'
  Invoke-LoggedCommand -Label 'Gradle assembleDebug' -Program $gradle -Arguments @('assembleDebug','--stacktrace','--console=plain')

  $apkSource = Join-Path $ProjectRoot 'android\app\build\outputs\apk\debug\app-debug.apk'
  if (-not (Test-Path $apkSource)) { throw ('Gradle meldete Erfolg, aber die APK wurde nicht gefunden: ' + $apkSource) }
  $releaseDir = Join-Path $ProjectRoot 'release'
  New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
  $apkTarget = Join-Path $releaseDir 'Muffon-2.5.0-debug.apk'
  Copy-Item $apkSource $apkTarget -Force

  Write-LogLine ''
  Write-LogLine 'BUILD ERFOLGREICH!'
  Write-LogLine ('APK: ' + $apkTarget)
  Write-LogLine ('Log: ' + $LogFile)
  exit 0
}
catch {
  Stop-Build $_.Exception.Message
}



