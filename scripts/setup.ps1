# RunIt — one-time project setup (Windows)
#
# Run from the project root:
#   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
#
# Safe to run again: existing files are kept, only missing ones are generated.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Step($msg) { Write-Host "`n-> $msg" -ForegroundColor Cyan }
function Save($path, $text) { [IO.File]::WriteAllText($path, $text) }  # UTF-8, no BOM

Write-Host "`n=== RunIt setup ===" -ForegroundColor Green

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Write-Host "Flutter is not on your PATH. Do README step 1 first, then open a NEW terminal." -ForegroundColor Red
  exit 1
}
flutter --version

$apps = @(
  @{ Dir = 'apps\runit_user';   Name = 'runit_user';   Label = 'RunIt' },
  @{ Dir = 'apps\runit_runner'; Name = 'runit_runner'; Label = 'RunIt Runner' }
)

foreach ($app in $apps) {
  $appDir = Join-Path $root $app.Dir
  Step "Generating Android + iOS folders for $($app.Name)"
  Push-Location $appDir
  flutter create --no-pub --org com.runitgh --project-name $app.Name --platforms android,ios .
  $code = $LASTEXITCODE
  Pop-Location
  if ($code -ne 0) { throw "flutter create failed for $($app.Name)" }

  # Home-screen name ("RunIt" instead of "runit_user").
  $manifest = Join-Path $appDir 'android\app\src\main\AndroidManifest.xml'
  if (Test-Path $manifest) {
    $xml = Get-Content $manifest -Raw
    $xml = $xml -replace 'android:label="[^"]*"', "android:label=`"$($app.Label)`""
    # Release builds need INTERNET in the main manifest (Supabase, fonts, maps).
    if ($xml -notmatch 'android.permission.INTERNET') {
      $xml = ([regex]'<application').Replace($xml, "<uses-permission android:name=`"android.permission.INTERNET`" />`n    <application", 1)
    }
    Save $manifest $xml
  }
  # Kotlin's incremental cache breaks on Windows when the project and the Pub
  # cache are on different drives (e.g. D:\ and C:\). Turn it off.
  $gradleProps = Join-Path $appDir 'android\gradle.properties'
  if ((Test-Path $gradleProps) -and -not (Select-String -Path $gradleProps -Pattern 'kotlin.incremental' -Quiet)) {
    Add-Content $gradleProps "`nkotlin.incremental=false"
  }
  # Slow or unstable connections: let Gradle downloads take up to 3 minutes.
  if ((Test-Path $gradleProps) -and -not (Select-String -Path $gradleProps -Pattern 'http.socketTimeout' -Quiet)) {
    Add-Content $gradleProps "`nsystemProp.org.gradle.internal.http.connectionTimeout=180000`nsystemProp.org.gradle.internal.http.socketTimeout=180000"
  }
  $plist = Join-Path $appDir 'ios\Runner\Info.plist'
  if (Test-Path $plist) {
    $p = Get-Content $plist -Raw
    $p = [regex]::Replace($p, '(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)', "`${1}$($app.Label)`${2}")
    Save $plist $p
  }
}

if (-not (Test-Path (Join-Path $root 'env.json'))) {
  Copy-Item (Join-Path $root 'env.example.json') (Join-Path $root 'env.json')
  Write-Host "`nCreated env.json - paste your Supabase URL and publishable key into it." -ForegroundColor Yellow
}

Step 'Adding Android permissions'
& (Join-Path $PSScriptRoot 'android-permissions.ps1')

Step 'Fetching packages for the whole workspace'
flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }

Step 'Checking the code'
flutter analyze
if ($LASTEXITCODE -ne 0) { Write-Host 'Analyzer reported issues above - send them over and we will fix them.' -ForegroundColor Yellow }
Push-Location (Join-Path $root 'packages\runit_core')
flutter test
if ($LASTEXITCODE -ne 0) { Write-Host 'Tests failed - send the output over.' -ForegroundColor Yellow }
Pop-Location

Write-Host "`nDone. Next: README -> 'Run the apps'." -ForegroundColor Green
