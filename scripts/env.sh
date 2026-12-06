# Sourced by the other scripts: the pinned toolchain for building Immich² from source.
# Flutter is pinned by mobile/mise.toml (3.47.2) and lives in ~/.local/share/flutter/<version>, outside the repo;
# the JDK (21) and the Android SDK and NDK are the ones the Mac already has (shared with HDM, never changed here).
FLUTTER_VERSION=3.47.2
export FLUTTER_ROOT="$HOME/.local/share/flutter/$FLUTTER_VERSION"
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME="$HOME/Library/Android/sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$HOME/.cargo/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true
# The repo root, whichever script sourced this file.
IMMICH2_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export IMMICH2_ROOT
SLOT="$HOME/.agents/library/herberts-preferences/scripts/slot.py"
