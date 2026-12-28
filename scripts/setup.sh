#!/usr/bin/env bash
# RunIt — one-time project setup (macOS / Linux). Use this on a Mac for iOS.
#
#   bash scripts/setup.sh
#
# Safe to run again: existing files are kept, only missing ones are generated.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

step() { printf '\n\033[36m-> %s\033[0m\n' "$1"; }

command -v flutter >/dev/null || { echo "Flutter is not on your PATH. Do README step 1 first."; exit 1; }
flutter --version

setup_app() {
  local dir="$1" name="$2" label="$3"
  step "Generating Android + iOS folders for $name"
  (cd "$root/$dir" && flutter create --no-pub --org com.runitgh --project-name "$name" --platforms android,ios .)

  local manifest="$root/$dir/android/app/src/main/AndroidManifest.xml"
  if [ -f "$manifest" ]; then
    perl -pi -e "s/android:label=\"[^\"]*\"/android:label=\"$label\"/" "$manifest"
    # Release builds need INTERNET in the main manifest (Supabase, fonts, maps).
    grep -q 'android.permission.INTERNET' "$manifest" || \
      perl -0pi -e 's/<application/<uses-permission android:name="android.permission.INTERNET" \/>\n    <application/' "$manifest"
  fi

  local props="$root/$dir/android/gradle.properties"
  [ -f "$props" ] && ! grep -q 'kotlin.incremental' "$props" && printf '\nkotlin.incremental=false\n' >> "$props"
  # Slow or unstable connections: let Gradle downloads take up to 3 minutes.
  [ -f "$props" ] && ! grep -q 'http.socketTimeout' "$props" && \
    printf 'systemProp.org.gradle.internal.http.connectionTimeout=180000\nsystemProp.org.gradle.internal.http.socketTimeout=180000\n' >> "$props"

  local plist="$root/$dir/ios/Runner/Info.plist"
  [ -f "$plist" ] && perl -0pi -e "s|(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)|\${1}$label\${2}|" "$plist"
}

setup_app apps/runit_user   runit_user   "RunIt"
setup_app apps/runit_runner runit_runner "RunIt Runner"

if [ ! -f env.json ]; then
  cp env.example.json env.json
  printf '\n\033[33mCreated env.json - paste your Supabase URL and publishable key into it.\033[0m\n'
fi

step "Adding Android permissions"
bash "$root/scripts/android-permissions.sh"

step "Fetching packages for the whole workspace"
flutter pub get

step "Checking the code"
flutter analyze || echo "Analyzer reported issues above - send them over and we will fix them."
(cd packages/runit_core && flutter test) || echo "Tests failed - send the output over."

printf '\n\033[32mDone. Next: README -> "Run the apps".\033[0m\n'
