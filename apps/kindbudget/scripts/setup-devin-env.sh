#!/usr/bin/env bash
set -euo pipefail

TOOLS_DIR="$HOME/tools"
SDK_DIR="$HOME/android-sdk"
mkdir -p "$TOOLS_DIR" "$SDK_DIR"

install_tarball() {
  local url="$1" dest="$2" archive="$3" kind="$4"
  if [ -x "$dest/bin/${kind}" ]; then
    return
  fi
  curl -fL "$url" -o "$archive"
  rm -rf "$dest" "$dest.tmp"
  mkdir -p "$dest" "$dest.tmp"
  case "$archive" in
    *.tar.xz) tar -xJf "$archive" -C "$dest.tmp" --strip-components=1 ;;
    *) tar -xzf "$archive" -C "$dest.tmp" --strip-components=1 ;;
  esac
  mv "$dest.tmp"/* "$dest"
  rm -rf "$dest.tmp"
}

install_tarball \
  "https://api.adoptium.net/v3/binary/latest/21/ga/linux/x64/jdk/hotspot/normal/eclipse" \
  "$TOOLS_DIR/jdk21" "$TOOLS_DIR/jdk21.tar.gz" java
install_tarball \
  "https://download.oracle.com/java/25/latest/jdk-25_linux-x64_bin.tar.gz" \
  "$TOOLS_DIR/jdk25" "$TOOLS_DIR/jdk25.tar.gz" java
install_tarball \
  "https://nodejs.org/dist/v26.15.1/node-v26.15.1-linux-x64.tar.xz" \
  "$TOOLS_DIR/node" "$TOOLS_DIR/node.tar.xz" node

if [ ! -x "$SDK_DIR/cmdline-tools/latest/bin/sdkmanager" ]; then
  curl -fL "https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip" -o "$TOOLS_DIR/cmdtools.zip"
  rm -rf "$TOOLS_DIR/cmdtools-tmp" "$SDK_DIR/cmdline-tools/latest"
  mkdir -p "$TOOLS_DIR/cmdtools-tmp" "$SDK_DIR/cmdline-tools"
  unzip -q "$TOOLS_DIR/cmdtools.zip" -d "$TOOLS_DIR/cmdtools-tmp"
  mv "$TOOLS_DIR/cmdtools-tmp/cmdline-tools" "$SDK_DIR/cmdline-tools/latest"
fi

SDKMANAGER="$SDK_DIR/cmdline-tools/latest/bin/sdkmanager"
export JAVA_HOME="$TOOLS_DIR/jdk21"
export PATH="$JAVA_HOME/bin:$PATH"
yes | "$SDKMANAGER" --sdk_root="$SDK_DIR" --licenses >/dev/null || true
# API 36 is the validated emulator target; the 36.1 image crashed SurfaceFlinger in Linux KVM validation.
"$SDKMANAGER" --sdk_root="$SDK_DIR" --install \
  'platform-tools' \
  'emulator' \
  'platforms;android-37.2' \
  'build-tools;37.0.0' \
  'system-images;android-36;google_apis;x86_64'

AVDMANAGER="$SDK_DIR/cmdline-tools/latest/bin/avdmanager"
if ! "$AVDMANAGER" list avd 2>/dev/null | grep -q 'Name: kbtest'; then
  echo no | "$AVDMANAGER" create avd \
    --name kbtest \
    --package 'system-images;android-36;google_apis;x86_64' \
    --device pixel_6 >/dev/null
fi

mkdir -p "$HOME/.gradle/init.d"
cat > "$HOME/.gradle/init.d/maven-central-mirror.init.gradle.kts" <<'GRADLE'
beforeSettings {
    val mirrorUrl = uri("https://maven-central.storage-download.googleapis.com/maven2/")
    pluginManagement.repositories {
        val mirror = maven { url = mirrorUrl }
        remove(mirror)
        addFirst(mirror)
    }
    dependencyResolutionManagement.repositories {
        val mirror = maven { url = mirrorUrl }
        remove(mirror)
        addFirst(mirror)
    }
}
GRADLE

if [ -n "${ENVRC:-}" ]; then
  {
    echo "JAVA_HOME=$TOOLS_DIR/jdk21"
    echo "ANDROID_HOME=$SDK_DIR"
    echo "ANDROID_SDK_ROOT=$SDK_DIR"
    echo "PATH=$TOOLS_DIR/node/bin:$TOOLS_DIR/jdk21/bin:\$PATH"
  } >> "$ENVRC"
fi
