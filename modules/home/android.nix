# Инструменты Android SDK в PATH (просили вживую 2026-11-06, "как добавить в
# path adb и т.п., установленные из Android Studio").
#
# Расположение SDK: Android Studio (desktop-apps.nix) по умолчанию ставит SDK
# в ~/Android/Sdk; путь не управляется Nix, на него лишь ссылаются.
#
# adb/fastboot берутся из nixpkgs (android-tools), а НЕ из platform-tools SDK:
# готовый adb от Google -- обычный динамически слинкованный бинарь Linux и не
# запускается на NixOS в простой оболочке (нет /lib64/ld-linux; сама Studio
# работает только потому, что nixpkgs оборачивает её в окружение FHS).
# Каталог platform-tools SDK всё равно добавлен в PATH, но *после* каталога из
# nixpkgs (home.packages попадает в ~/.nix-profile/bin, который идёт раньше
# записей sessionPath), так что `adb` разрешается в рабочий, а остальные
# бинарники platform-tools остаются доступными.
#
# Оговорка: emulator/sdkmanager из SDK -- такие же готовые бинарники; если в
# терминале они падают с "No such file or directory", запускайте их из
# Android Studio (окружение FHS) или включите programs.nix-ld.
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
