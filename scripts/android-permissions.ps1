# Android setup RunIt needs in both apps (safe to run more than once):
#   permissions, app-launch queries, notification channel, desugaring;
#   runner app: full-screen ringing over the lock screen + ringtone resource.
#
#   powershell -ExecutionPolicy Bypass -File scripts\android-permissions.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

# Lets url_launcher open the dialer, SMS and maps/browser on Android 11+.
$queries = @'
    <queries>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="sms" /></intent>
    </queries>
'@

foreach ($app in @('runit_user', 'runit_runner')) {
  $android = Join-Path $root "apps\$app\android"
  $manifest = Join-Path $android 'app\src\main\AndroidManifest.xml'
  if (-not (Test-Path $manifest)) { Write-Host "Skipping $app (no android folder yet)"; continue }
  $xml = Get-Content $manifest -Raw
  $added = @()

  $permissions = @(
    'android.permission.INTERNET',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.VIBRATE',
    'android.permission.POST_NOTIFICATIONS'
  )
  if ($app -eq 'runit_runner') { $permissions += 'android.permission.USE_FULL_SCREEN_INTENT' }

  foreach ($p in $permissions) {
    if ($xml -notmatch [regex]::Escape("`"$p`"")) {
      $xml = ([regex]'<application').Replace($xml, "<uses-permission android:name=`"$p`" />`n    <application", 1)
      $added += $p
    }
  }
  if ($xml -notmatch 'android.intent.action.DIAL') {
    $xml = ([regex]'<application').Replace($xml, "$($queries.Trim())`n    <application", 1)
    $added += 'launch queries'
  }
  if ($xml -notmatch 'default_notification_channel_id') {
    $xml = ([regex]'</application>').Replace($xml, "    <meta-data android:name=`"com.google.firebase.messaging.default_notification_channel_id`" android:value=`"orders`" />`n    </application>", 1)
    $added += 'notification channel'
  }

  if ($app -eq 'runit_runner') {
    if ($xml -notmatch 'showWhenLocked') {
      $xml = ([regex]'android:name="\.MainActivity"').Replace($xml, "android:name=`".MainActivity`"`n            android:showWhenLocked=`"true`"`n            android:turnScreenOn=`"true`"", 1)
      $added += 'ring over lock screen'
    }
    $raw = Join-Path $android 'app\src\main\res\raw'
    New-Item -ItemType Directory -Force $raw | Out-Null
    Copy-Item (Join-Path $root 'apps\runit_runner\assets\sounds\ring.wav') (Join-Path $raw 'ring.wav') -Force
    [IO.File]::WriteAllText((Join-Path $raw 'keep.xml'),
      "<?xml version=`"1.0`" encoding=`"utf-8`"?>`n<resources xmlns:tools=`"http://schemas.android.com/tools`" tools:keep=`"@raw/ring`" />`n")
  }

  [IO.File]::WriteAllText($manifest, $xml)

  # flutter_local_notifications needs Java 8+ APIs on older phones.
  $gradle = Join-Path $android 'app\build.gradle.kts'
  if (Test-Path $gradle) {
    $g = Get-Content $gradle -Raw
    if ($g -notmatch 'isCoreLibraryDesugaringEnabled') {
      $g = ([regex]'compileOptions \{').Replace($g, "compileOptions {`n        isCoreLibraryDesugaringEnabled = true", 1)
      $added += 'desugaring'
    }
    if ($g -notmatch 'desugar_jdk_libs') {
      $g += "`ndependencies {`n    coreLibraryDesugaring(`"com.android.tools:desugar_jdk_libs:2.1.4`")`n}`n"
    }
    [IO.File]::WriteAllText($gradle, $g)
  }

  if ($added.Count) { Write-Host "$app : added $($added -join ', ')" -ForegroundColor Green }
  else { Write-Host "$app : already up to date" }
}
