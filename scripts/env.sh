# Sourced by the other scripts: the pinned toolchain for building Immich² from source, on the Mac or on the Linux
# worker (scripts/linux.sh runs the scripts there).
# Flutter is pinned by android/mise.toml and lives in ~/.local/share/flutter/<version>, outside the repo; a version
# not there yet is cloned once from Flutter's GitHub at its tag. The JDK (21) and the Android SDK and NDK are the ones
# each machine already has (shared with HDM, never changed here).
FLUTTER_VERSION=$(sed -n '/flutter\/flutter"\]/,/^version/s/^version = "\(.*\)"/\1/p' \
  "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)/android/mise.toml")
[ -n "$FLUTTER_VERSION" ] || { echo "env.sh: no Flutter version in android/mise.toml" >&2; return 1 2>/dev/null || exit 1; }
export FLUTTER_ROOT="$HOME/.local/share/flutter/$FLUTTER_VERSION"
if [ ! -x "$FLUTTER_ROOT/bin/flutter" ]; then
  echo "env.sh: installing Flutter $FLUTTER_VERSION in $FLUTTER_ROOT" >&2
  rm -rf "$FLUTTER_ROOT.partial"
  git clone -q --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$FLUTTER_ROOT.partial" &&
    mv "$FLUTTER_ROOT.partial" "$FLUTTER_ROOT" ||
    { echo "env.sh: Flutter $FLUTTER_VERSION could not be installed" >&2; return 1 2>/dev/null || exit 1; }
fi
IMMICH2_OS=$(uname -s)
if [ "$IMMICH2_OS" = Darwin ]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
  export ANDROID_HOME="$HOME/Library/Android/sdk"
else
  export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
  export ANDROID_HOME="$HOME/Android/Sdk"
fi
export ANDROID_SDK_ROOT="$ANDROID_HOME"
# The AV1 decoder (rav1d, in core/) assembles its x86 kernels with nasm; upstream gets it through mise.
command -v nasm >/dev/null || [ ! -x /opt/homebrew/bin/nasm ] || export PATH="/opt/homebrew/bin:$PATH"
command -v nasm >/dev/null ||
  echo "env.sh: nasm is missing (brew install nasm on the Mac, apt install nasm on Linux); the x86_64 build will fail" >&2
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$HOME/.cargo/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true
# The repo root, whichever script sourced this file.
IMMICH2_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export IMMICH2_ROOT
SLOT="$HOME/.agents/library/owner-preferences/scripts/slot.py"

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
