# Sourced by the emulator scripts: adb steps they share.

# install_fresh APK PACKAGE: installs APK as a new app. A copy already there, whatever key signed it, is uninstalled
# first: `adb install -r` refuses an APK signed with another key (INSTALL_FAILED_UPDATE_INCOMPATIBLE), e.g. a release
# signed with Immich²'s own key (docs/design/release.md) left where a test installs a debug-signed one.
install_fresh() {
  adb uninstall "$2" >/dev/null 2>&1 || true
  adb install "$1" >/dev/null
}
