# Sourced by the emulator scripts: adb steps they share.

# Never reset a hardware phone or another project's emulator, even if ANDROID_SERIAL was inherited.
require_test_emulator() {
  if ! [[ "$ANDROID_SERIAL" =~ ^emulator-[0-9]+$ ]] ||
     [ "$(adb -s "$ANDROID_SERIAL" emu avd name | tr -d '\r' | sed -n '1p')" != immich2-test ] ||
     [ "$(adb -s "$ANDROID_SERIAL" shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ]; then
    echo "device test requires the immich2-test emulator" >&2
    exit 1
  fi
}

# install_fresh APK PACKAGE: installs APK as a new app. A copy already there, whatever key signed it, is uninstalled
# first: `adb install -r` refuses an APK signed with another key (INSTALL_FAILED_UPDATE_INCOMPATIBLE), e.g. a release
# signed with Immich²'s own key (docs/design/release.md) left where a test installs a debug-signed one.
install_fresh() {
  adb uninstall "$2" >/dev/null 2>&1 || true
  adb install "$1" >/dev/null
}
