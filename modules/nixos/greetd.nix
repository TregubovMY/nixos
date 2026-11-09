# Дисплейный менеджер для сессии Hyprland (system-plan.md его нигде не
# называл -- пробел, найденный вживую при репетиции hosts/mimir-vm-full:
# без дисплейного менеджера каждую загрузку попадаешь в голый TTY, и
# `Hyprland` приходилось набирать руками).
#
# 2026-10-18: переключено с greetd+tuigreet (TUI-приглашение -- простой
# чёрный текстовый экран, замечено вживую как выглядящий "странный"/
# сломанный, а не как обычный экран входа) на services.displayManager.dms-greeter:
# собственный модуль NixOS из nixpkgs для графического greeter'а greetd от
# DankMaterialShell (nixos/modules/services/display-managers/dms-greeter.nix,
# подтверждено, что присутствует в закреплённой ревизии nixpkgs этого
# репозитория после обновления nixpkgs 2026-10-15). Он запускает настоящий
# экземпляр Hyprland+Quickshell/DMS от выделенного системного пользователя
# `dms-greeter`, чтобы нарисовать интерфейс входа -- та же визуальная
# система, что и у настоящей десктопной сессии, а не вручную собранный
# экран входа -- а после аутентификации передаёт управление выбранной сессии
# по обычному протоколу greetd. Под капотом по-прежнему greetd (документированная
# минимальная связка с вики Hyprland для машины только с Wayland и одним
# композитором), просто тематизированный интерфейс на Quickshell вместо TUI
# tuigreet -- а не скачок к полноценному дисплейному менеджеру окружения
# рабочего стола (SDDM/GDM).
#
# Сам модуль задаёт services.greetd.enable/settings (mkDefault) и всю
# обвязку (служба PAM, системный пользователь, каталог кэша в
# /var/lib/dms-greeter) -- объявлять здесь для этого больше ничего не нужно.
{ ... }:
{
  services.displayManager.dms-greeter = {
    enable = true;
    # Должно совпадать с `programs.<имя>.enable` -- programs.hyprland.enable
    # задан в modules/nixos/hyprland.nix; модуль сам проверяет это assert'ом.
    compositor.name = "hyprland";
    # Копирует ~/.config/DankMaterialShell/settings.json,
    # ~/.local/state/DankMaterialShell/session.json и
    # ~/.cache/DankMaterialShell/dms-colors.json пользователя max в
    # собственный кэш greeter'а /var/lib/dms-greeter (собственная логика
    # configFilesFromHome модуля) при каждом старте greetd -- так что экран
    # входа показывает те же обои/тему/цвета, что и настоящий десктоп, а не
    # стандартные значения DMS. Копия только для чтения, а не общий файл
    # состояния -- пользователь greeter'а никогда не пишет обратно в
    # домашний каталог max.
    configHome = "/home/max";
  };

  # Настоящая первопричина «автозапуск не работает» (XDG autostart молча не
  # запускался -- записи ~/.config/autostart/*.desktop вроде Bitwarden/
  # Telegram/Throne никогда не стартовали), найденная вживую 2026-10-18:
  # прежний `--cmd start-hyprland` у tuigreet запускал композитор напрямую,
  # полностью минуя UWSM, несмотря на programs.hyprland.withUWSM = true
  # (подтверждено вживую -- в дереве процессов нет `uwsm`,
  # `xdg-desktop-autostart.target` и все юниты `wayland-session*`/
  # `wayland-wm*` всю сессию оставались незагруженными/игнорировались).
  # Именно собственная цепочка сессии UWSM запускает
  # `xdg-desktop-autostart.target` (подтверждено в nixpkgs
  # nixos/modules/system/boot/systemd/user.nix и .../none.nix) -- её просто
  # никогда не задействовали. Настоящая точка входа UWSM -- файл сессии
  # `hyprland-uwsm.desktop`, который собственный модуль Hyprland в nixpkgs уже
  # генерирует (`Exec=uwsm start -e -D Hyprland hyprland.desktop`,
  # подтверждено наличие в /run/current-system/sw/share/wayland-sessions/)
  # -- прежний комментарий здесь предполагал, что голый `start-hyprland`
  # верен и для пути через UWSM; это предположение было неверным, вот
  # исправление. dms-greeter определяет сессию для запуска через
  # services.displayManager.defaultSession (nixos/modules/services/
  # display-managers/default.nix, проверяется по обнаруженным
  # sessionData.sessionNames -- "hyprland-uwsm" одно из них, потому что
  # programs.hyprland задаёт services.displayManager.sessionPackages своим
  # пакетом, в котором есть и hyprland.desktop, и hyprland-uwsm.desktop).
  services.displayManager.defaultSession = "hyprland-uwsm";

  # Secret Service (системная связка ключей), разблокируемая паролем входа,
  # набранным в greeter (pam_gnome_keyring в его стеке PAM), так что второй
  # пароль никто не спрашивает. Добавлено 2026-10-06 ради DankCalendar,
  # который хранит токены Google OAuth в связке ключей
  # (modules/home/calendar.nix); Chrome, VS Code и прочие используют тот же
  # Secret Service, когда он есть, вместо более слабых запасных вариантов.
  # Подключено на обе службы PAM: "greetd" (фиксированное собственное имя
  # службы PAM у greetd, используется для самой передачи сессии) и
  # "dms-greeter" (отдельная собственная служба PAM модуля -- подтверждено
  # в его исходнике, используется для собственного диалога аутентификации
  # интерфейса greeter'а, например аппаратной проверки fprintd) -- включать
  # её безвредно на любой, если конкретный путь аутентификации её не
  # использует, поэтому покрыты обе, а не угадывается, какая именно
  # запускает разблокировку связки ключей.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;
  security.pam.services.dms-greeter.enableGnomeKeyring = true;
}
