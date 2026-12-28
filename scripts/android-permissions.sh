#!/usr/bin/env bash
# Android setup RunIt needs in both apps (safe to run more than once):
#   permissions, app-launch queries, notification channel, desugaring;
#   runner app: full-screen ringing over the lock screen + ringtone resource.
#   bash scripts/android-permissions.sh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

for app in runit_user runit_runner; do
  android="$root/apps/$app/android"
  manifest="$android/app/src/main/AndroidManifest.xml"
  [ -f "$manifest" ] || { echo "Skipping $app (no android folder yet)"; continue; }

  perms="android.permission.INTERNET android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION android.permission.VIBRATE android.permission.POST_NOTIFICATIONS"
  [ "$app" = runit_runner ] && perms="$perms android.permission.USE_FULL_SCREEN_INTENT"
  for p in $perms; do
    grep -q "\"$p\"" "$manifest" || \
      perl -0pi -e "s|<application|<uses-permission android:name=\"$p\" />\n    <application|" "$manifest"
  done
  grep -q 'android.intent.action.DIAL' "$manifest" || perl -0pi -e 's|<application|<queries>\n        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>\n        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>\n        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="sms" /></intent>\n    </queries>\n    <application|' "$manifest"
  # Status notifications land on our "orders" channel.
  grep -q 'default_notification_channel_id' "$manifest" || perl -0pi -e 's|</application>|    <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="orders" />\n    </application>|' "$manifest"

  if [ "$app" = runit_runner ]; then
    # Ring over the lock screen.
    grep -q 'showWhenLocked' "$manifest" || perl -0pi -e 's|android:name="\.MainActivity"|android:name=".MainActivity"\n            android:showWhenLocked="true"\n            android:turnScreenOn="true"|' "$manifest"
    raw="$android/app/src/main/res/raw"
    mkdir -p "$raw"
    cp "$root/apps/runit_runner/assets/sounds/ring.wav" "$raw/ring.wav"
    printf '%s\n' '<?xml version="1.0" encoding="utf-8"?>' '<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@raw/ring" />' > "$raw/keep.xml"
  fi

  # flutter_local_notifications needs Java 8+ APIs on older phones.
  gradle="$android/app/build.gradle.kts"
  if [ -f "$gradle" ]; then
    grep -q 'isCoreLibraryDesugaringEnabled' "$gradle" || perl -0pi -e 's|compileOptions \{|compileOptions {\n        isCoreLibraryDesugaringEnabled = true|' "$gradle"
    grep -q 'desugar_jdk_libs' "$gradle" || printf '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n' >> "$gradle"
  fi
  echo "$app: Android setup checked"
done
