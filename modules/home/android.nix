# Android SDK tools in PATH (asked live 2026-11-06, "как добавить в path
# adb и т.п., установленные из Android Studio").
#
# SDK location: Android Studio (desktop-apps.nix) installs the SDK to
# ~/Android/Sdk by default; the path is not managed by Nix, just referenced.
#
# adb/fastboot come from nixpkgs (android-tools), NOT from the SDK's
# platform-tools: Google's prebuilt adb is a generic dynamically-linked
# Linux binary and does not run on NixOS in a plain shell (no
# /lib64/ld-linux; Studio itself works only because nixpkgs wraps it in
# an FHS env). The SDK's platform-tools dir is still added to PATH, but
# *after* the nixpkgs one (home.packages lands in ~/.nix-profile/bin,
# which precedes sessionPath entries), so `adb` resolves to the working
# one while other platform-tools binaries stay reachable.
#
# Caveat: emulator/sdkmanager from the SDK are the same kind of prebuilt
# binaries; if they fail with "No such file or directory" in a terminal,
# run them from Android Studio (FHS env) or enable programs.nix-ld.
{ pkgs, ... }:
{
  home.packages = [ pkgs.android-tools ];

  home.sessionVariables = {
    ANDROID_HOME = "$HOME/Android/Sdk";
    ANDROID_SDK_ROOT = "$HOME/Android/Sdk";
  };

  home.sessionPath = [
    "$HOME/Android/Sdk/platform-tools"
    "$HOME/Android/Sdk/emulator"
    "$HOME/Android/Sdk/cmdline-tools/latest/bin"
  ];
}
