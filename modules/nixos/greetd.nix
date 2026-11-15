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
{ config, lib, pkgs, ... }:
let
  # Опция в nixpkgs переименована dms-greeter -> dux-greeter (ревизия d5cc683,
  # обновление 2026-11-15; старое имя ещё работает, но с предупреждением).
  # Переименован только путь опции: бинарь `dms-greeter`, пользователь, служба
  # PAM и каталог /var/lib/dms-greeter в модуле остались прежними (сверено по
  # nixos/modules/services/display-managers/dux-greeter.nix).
  cfg = config.services.displayManager.dux-greeter;
  user = config.mainUser;
  home = config.users.users.${user}.home;
  cursor = config.home-manager.users.${user}.home.pointerCursor;
  cacheDir = "/var/lib/dms-greeter";

  # Конфиг Hyprland для экрана входа (жалоба 2026-11-13: «окно входа другое:
  # второй экран перевёрнут, мышка другая»). Greeter -- это отдельный Hyprland
  # от пользователя dms-greeter со СВОИМ минимальным конфигом: ни раскладки
  # мониторов, ни темы курсора, ни настроек ввода основной сессии в нём нет,
  # поэтому повёрнутый монитор показывался неповёрнутым, а курсор был
  # стандартный. Раскладку мониторов пользователь настраивает в интерфейсе
  # DMS, она лежит в ~/.config/hypr/dms/outputs.lua (не в Nix и своя на каждой
  # машине), так что сюда она попадает КОПИЕЙ при каждом старте greetd
  # (preStart ниже) -- тем же способом, каким модуль dms-greeter уже копирует
  # settings.json и обои (configHome).
  # Первые строки (DMS_RUN_GREETER, disable_hyprland_logo) -- то, что greeter
  # пишет сам, когда своего конфига нет; с `-C` он берёт файл как есть и лишь
  # дописывает запуск интерфейса (проверено на заглушке компоновщика
  # 2026-11-13: расширение .lua -> Lua-конфиг, иначе старый синтаксис).
  # pcall вокруг раскладки: битый или отсутствующий outputs.lua не должен
  # оставить без экрана входа.
  greeterLua = pkgs.writeText "dms-greeter-hyprland.lua" ''
    hl.env("DMS_RUN_GREETER", "1")
    hl.env("XCURSOR_PATH", "/run/current-system/sw/share/icons")
    hl.env("XCURSOR_THEME", "${cursor.name}")
    hl.env("XCURSOR_SIZE", "${toString cursor.size}")
    hl.env("HYPRCURSOR_THEME", "${cursor.name}")
    hl.env("HYPRCURSOR_SIZE", "${toString cursor.size}")

    hl.config({
      misc = {
        disable_hyprland_logo = true,
      },
      -- Те же раскладки, что в сессии (modules/home/hyprland.nix, блок INPUT):
      -- пароль с русскими буквами набирается так же, как после входа.
      input = {
        kb_layout = "us,ru",
        kb_options = "grp:caps_toggle",
      },
    })

    local outputs = loadfile("${cacheDir}/hypr-outputs.lua")
    if outputs then
      pcall(outputs)
    end

    hl.on("hyprland.start", function()
      hl.exec_cmd("hyprctl setcursor ${cursor.name} ${toString cursor.size}")
    end)
  '';
in
{
  # Тема курсора основной сессии ставится home-manager'ом в профиль
  # пользователя; пользователю dms-greeter она оттуда не видна.
  environment.systemPackages = [ cursor.package ];

  # Та же команда, что собирает модуль dms-greeter (его greeterScript: PATH с
  # quickshell/композитором/glib + `dms-greeter --cache-dir ... --command`),
  # плюс `-C <наш .lua>`. Через опцию compositor.customConfig этого не сделать:
  # модуль пишет её в файл БЕЗ расширения, и greeter считает его конфигом
  # старого синтаксиса. При обновлении nixpkgs сверять с
  # nixos/modules/services/display-managers/dux-greeter.nix.
  services.greetd.settings.default_session.command = lib.mkForce (toString (pkgs.writeShellScript "dms-greeter-start" ''
    export PATH=$PATH:${lib.makeBinPath [ cfg.quickshell.package config.programs.hyprland.package pkgs.glib ]}
    exec ${cfg.package}/bin/dms-greeter --cache-dir ${cacheDir} --command hyprland -C ${greeterLua}
  ''));

  # Раскладка мониторов основной сессии -> greeter (см. greeterLua выше).
  # mkAfter: после собственного preStart модуля, который делает `cd` в каталог
  # кэша и копирует настройки DMS. Копия, а не чтение на месте: ~/.config
  # закрыт для пользователя dms-greeter (0700), preStart выполняется от root.
  systemd.services.greetd.preStart = lib.mkAfter ''
    if [ -f "${home}/.config/hypr/dms/outputs.lua" ]; then
      install -m644 "${home}/.config/hypr/dms/outputs.lua" ${cacheDir}/hypr-outputs.lua
    else
      rm -f ${cacheDir}/hypr-outputs.lua
    fi
  '';

  services.displayManager.dux-greeter = {
    enable = true;
    # Должно совпадать с `programs.<имя>.enable` -- programs.hyprland.enable
    # задан в modules/nixos/hyprland.nix; модуль сам проверяет это assert'ом.
    compositor.name = "hyprland";
    # Копирует ~/.config/DankMaterialShell/settings.json,
    # ~/.local/state/DankMaterialShell/session.json и
    # ~/.cache/DankMaterialShell/dms-colors.json основного пользователя в
    # собственный кэш greeter'а /var/lib/dms-greeter (собственная логика
    # configFilesFromHome модуля) при каждом старте greetd -- так что экран
    # входа показывает те же обои/тему/цвета, что и настоящий десктоп, а не
    # стандартные значения DMS. Копия только для чтения, а не общий файл
    # состояния -- пользователь greeter'а никогда не пишет обратно в
    # домашний каталог пользователя.
    configHome = config.users.users.${config.mainUser}.home;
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
