# Sourced by the other scripts: the pinned toolchain for building Immich² from source, on the Mac or on the Linux
# worker (scripts/linux.sh runs the scripts there).
# Flutter is pinned by mobile/mise.toml (3.47.2) and lives in ~/.local/share/flutter/<version>, outside the repo;
# the JDK (21) and the Android SDK and NDK are the ones each machine already has (shared with HDM, never changed here).
FLUTTER_VERSION=3.47.2
export FLUTTER_ROOT="$HOME/.local/share/flutter/$FLUTTER_VERSION"
IMMICH2_OS=$(uname -s)
if [ "$IMMICH2_OS" = Darwin ]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
  export ANDROID_HOME="$HOME/Library/Android/sdk"
else
  export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
  export ANDROID_HOME="$HOME/Android/Sdk"
fi
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$HOME/.cargo/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true
# The repo root, whichever script sourced this file.
IMMICH2_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export IMMICH2_ROOT
SLOT="$HOME/.agents/library/herberts-preferences/scripts/slot.py"

# heavy GB WHO -- COMMAND...: runs a heavy command under the Mac's "mac" slot.
# Without slot.py (a clone on another machine), it just runs. On Linux it just runs: scripts/linux.sh
# holds the Mac's slots ("linux" while it builds, "emulator-linux" for an emulator run's emulator phase).
heavy() {
  local gb=$1 who=$2
  shift 3
  if [ "$IMMICH2_OS" = Darwin ] && [ -z "${SLOT_HELD:-}" ] && [ -f "$SLOT" ]; then
    python3 "$SLOT" run mac --gb "$gb" --who "$who" -- "$@"
  else
    "$@"
  fi
}
