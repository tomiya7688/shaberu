#!/usr/bin/env bash
# Godot 4.7.2 + Android SDK/emulator + Wine (Windows) + Xvfb (Linux) on Ubuntu 24.04, as root.
set -euo pipefail

GODOT_VER=4.7.2
BASE=https://github.com/godotengine/godot/releases/download/${GODOT_VER}-stable
SDK=/opt/android-sdk
CACHE=/tmp/devsetup
mkdir -p "$CACHE" "$SDK/cmdline-tools"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq || true
apt-get install -y -qq unzip curl wine64 wine xvfb xauth x11-utils pulseaudio \
  libgl1-mesa-dri mesa-vulkan-drivers libasound2-plugins openjdk-17-jdk-headless >/dev/null

fetch() { [ -s "$CACHE/$2" ] || { curl -fsSL --retry 3 -o "$CACHE/$2.part" "$1" && mv "$CACHE/$2.part" "$CACHE/$2"; }; }

# Godot editor
if [ ! -x /opt/godot/godot ]; then
  fetch "$BASE/Godot_v${GODOT_VER}-stable_linux.x86_64.zip" godot.zip
  mkdir -p /opt/godot
  unzip -oq "$CACHE/godot.zip" -d /opt/godot
  mv "/opt/godot/Godot_v${GODOT_VER}-stable_linux.x86_64" /opt/godot/godot
fi
ln -sf /opt/godot/godot /usr/local/bin/godot

# Export templates (Linux, Windows, Android only)
TPL=/root/.local/share/godot/export_templates/${GODOT_VER}.stable
if [ ! -f "$TPL/android_debug.apk" ]; then
  fetch "$BASE/Godot_v${GODOT_VER}-stable_export_templates.tpz" templates.tpz
  mkdir -p "$TPL"
  unzip -oqj "$CACHE/templates.tpz" 'templates/version.txt' 'templates/linux_*x86_64' \
    'templates/windows_*x86_64*' 'templates/android_*' -d "$TPL"
  rm "$CACHE/templates.tpz"
fi

# Android SDK and emulator
if [ ! -x "$SDK/cmdline-tools/latest/bin/sdkmanager" ]; then
  fetch https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip cmdline.zip
  unzip -oq "$CACHE/cmdline.zip" -d "$SDK/cmdline-tools"
  mv "$SDK/cmdline-tools/cmdline-tools" "$SDK/cmdline-tools/latest"
fi
SM="$SDK/cmdline-tools/latest/bin/sdkmanager"
yes | "$SM" --licenses >/dev/null 2>&1 || true
"$SM" --install platform-tools emulator "build-tools;35.0.1" "platforms;android-35" \
  "system-images;android-34;google_apis;x86_64" >/dev/null
echo no | "$SDK/cmdline-tools/latest/bin/avdmanager" create avd --force -n test \
  -k "system-images;android-34;google_apis;x86_64" -d pixel_5 >/dev/null

# Debug keystore and Godot editor settings
JAVA17=/usr/lib/jvm/java-17-openjdk-amd64
KS=/root/.android/debug.keystore
mkdir -p /root/.android /root/.config/godot
[ -f "$KS" ] || "$JAVA17/bin/keytool" -genkeypair -keystore "$KS" -storepass android -keypass android \
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
SETTINGS=/root/.config/godot/editor_settings-4.7.tres
[ -f "$SETTINGS" ] || cat >"$SETTINGS" <<EOF
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$SDK"
export/android/java_sdk_path = "$JAVA17"
export/android/debug_keystore = "$KS"
export/android/debug_keystore_user = "androiddebugkey"
export/android/debug_keystore_pass = "android"
EOF
echo "setup done"
