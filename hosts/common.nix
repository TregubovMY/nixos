# Всё, что общее для каждой машины этого репозитория. Машина — это папка
# hosts/<имя>/ с configuration.nix, который импортирует этот файл и
# задаёт networking.hostName = "<имя>"; плюс свой facter.json (отчёт о
# железе, его пишет bin/install-host на самой машине). flake.nix превращает
# каждую такую папку в nixosConfigurations.<имя>, так что ноутбук и
# рабочий ПК живут в git рядом (2026-10-06; раньше mimir был единственным
# хостом, а путь к отчёту о железе был зафиксирован).
#
# История решений ниже (facter вместо hardware-configuration.nix, диск
# передаётся при установке, пользователь без пароля, находки репетиций):
# до 2026-10-06 этот файл был hosts/mimir/configuration.nix, см. историю git
# и docs/INSTALL.md.
{ config, lib, pkgs, ... }:
let
  # Отчёт о железе этой машины, рядом с её configuration.nix.
  hostFacter = ./. + "/${config.networking.hostName}/facter.json";
  user = config.mainUser;
in
{
  # Имя основного пользователя -- одно место вместо зашитого по модулям `max`
  # (ревью 2026-11-13: репозиторий заявлен переносимым между людьми). Другой
  # человек задаёт своё в локальных настройках (local.example/default.nix).
  options.mainUser = lib.mkOption {
    type = lib.types.str;
    default = "max";
    description = "Login name of the machine's main (human) user.";
  };
  # Где на машине лежит checkout этого репозитория: на него указывают
  # «живые» симлинки ~/.config/nvim (modules/home/neovim.nix). bin/install-host
  # кладёт его в ~/code/nixos; если держите в другом месте -- задайте здесь,
  # иначе ссылки будут битыми (ревью 2026-11-13).
  options.repoCheckout = lib.mkOption {
    type = lib.types.str;
    default = "${config.users.users.${user}.home}/code/nixos";
    description = "Absolute path of this repository's checkout on the machine.";
  };
  options.localConfig = {
    # Заготовка local.example ставит true; в своей копии строку удалить.
    isExample = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Set by local.example only: the real local settings are not applied.";
    };
    # Машина, которая без локальных настроек неработоспособна (нет папок VM,
    # корпоративных CA, идентичности git), ставит true в своём
    # configuration.nix: тогда сборка с заготовкой -- ОШИБКА, а не
    # предупреждение. Появилось 2026-11-15: за один день система трижды была
    # переключена голым `nixos-rebuild` вместо `make switch`, предупреждение в
    # выводе сборки каждый раз осталось незамеченным, а пропажа настроек
    # всплывала позже («Author identity unknown», FAIL в agent-vm test).
    required = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Fail the build when the real local settings are not applied (local.example stub in use).";
    };
    dir = lib.mkOption {
      type = lib.types.str;
      default = "${config.users.users.${user}.home}/.config/nixos-local";
      description = "Where the real local settings directory lives on the machine (flake.nix, inputs.local).";
    };
  };

  imports = [
    ./disk-config.nix # общая раскладка, сам диск выбирается при установке
    ../modules/nixos/secure-boot.nix # не boot.nix — lanzaboote
      # заменяет systemd-boot, а не накладывается поверх него (secure-boot.nix
      # сам принудительно отключает boot.loader.systemd-boot.enable); mimir
      # нужен Secure Boot по system-plan.md §2/§4.
    ../modules/nixos/base.nix
    ../modules/nixos/desktop-apps.nix
    ../modules/nixos/claude-managed.nix
    ../modules/nixos/firefox.nix
    ../modules/nixos/corp-ca.nix # корпоративные CA (система + Firefox); значения -- в локальных настройках
    ../modules/nixos/opencode.nix # конфиг opencode из локальных настроек (хост + VM)
    ../modules/nixos/exit-identity.nix # TZ exit-ноды для Firefox/Chrome (правдоподобность прокси)
    ../modules/nixos/hyprland.nix
    ../modules/nixos/audio-rt.nix # без RLIMIT_RTTIME у pipewire-клиентов: quickshell иначе тихо убивается ядром
    ../modules/nixos/greetd.nix
    ../modules/nixos/nix-settings.nix
    ../modules/nixos/dev-databases.nix
    ../modules/nixos/podman.nix
    ../modules/nixos/agent-vm.nix # microVM с Docker для агентов, интернет только через фильтрующий прокси
    ../modules/nixos/diagnostics.nix # журнал подольше, трассировка вызывающего ssh, лог Bitwarden -> журнал
    ../modules/nixos/home-manager.nix
    ../modules/nixos/nix-ld.nix
    ../modules/nixos/notebooklm-tooling.nix
    ../modules/nixos/remote-access.nix # ssh + удалённый экран (vnc) + порты LocalSend
  ];

  config = {
  assertions = [{
    assertion = !(config.localConfig.required && config.localConfig.isExample);
    message = "${config.networking.hostName} needs the local settings, but the flake input `local` is the local.example stub. Build with `make switch HOST=${config.networking.hostName}` / `make dry` / `make check` (they pass --override-input local path:~/.config/nixos-local), not bare nixos-rebuild. See flake.nix, inputs.local.";
  }];

  # Появляется только после запуска bin/install-host на машине. Без него
  # хост всё равно вычисляется (так что `nix flake check` работает до
  # установки), но в initrd не будет настоящих драйверов накопителей — отсюда
  # предупреждение, а bin/install-host отказывается продолжать, если отчёт
  # не был создан.
  hardware.facter.reportPath = lib.mkIf (builtins.pathExists hostFacter) hostFacter;

  # `sudo make switch` запускает nix от root, а репозиторий принадлежит
  # пользователю: libgit2 (встроенный в nix git-фетчер flake'ов) отказывается
  # открывать чужой каталог -- "repository path ... is not owned by current
  # user (libgit2 error code = 7)", найдено 2026-11-24 на шаге сборки
  # nixos-rebuild. safe.directory в системном /etc/gitconfig (его читает и
  # libgit2 под root) снимает проверку именно для этого checkout, а не для
  # всего диска (в отличие от '*', которое bin/agent-vm ставит в одноразовой VM).
  programs.git = {
    enable = true;
    config.safe.directory = [ config.repoCheckout ];
  };
  warnings = lib.optional (!builtins.pathExists hostFacter)
    "hosts/${config.networking.hostName}/facter.json is missing: run bin/install-host on that machine (it writes the hardware report)."
    # Забытый --override-input (голый `nixos-rebuild` вместо `make switch`)
    # молча убрал бы корпоративные CA, идентичность git и монтирования VM.
    ++ lib.optional config.localConfig.isExample
      "local settings are NOT applied (flake input `local` is the local.example stub): build with `make switch`/`make dry`, which pass --override-input local path:~/.config/nixos-local (flake.nix, inputs.local).";

  # Демон гостевого агента SPICE — только когда отчёт facter говорит, что это
  # гость QEMU/KVM (репетиция в VM, docs/INSTALL.md), и никогда на
  # настоящем ноутбуке. Даёт общий буфер обмена хост<->VM и подсказки по
  # дисплею. Ограничение: апстримный агент говорит только с буфером
  # обмена X11; под Hyprland это значит, что копирование хост→VM работает,
  # а VM→хост часто нет (нужен Wayland-форк spice-vdagent, его нет в
  # nixpkgs). Клиент spice-vdagent для сессии уже установлен (притянут
  # virt-manager) и запускается через свою XDG-запись автозапуска.
  services.spice-vdagentd.enable = config.hardware.facter.detected.virtualisation.qemu.enable;

  # Здесь намеренно остаётся false — это общее значение по умолчанию для ЛЮБОГО
  # хоста, в том числе ещё не установленного, а HTTP 451 от
  # download.jetbrains.com (комментарий в самом desktop-apps.nix)
  # случается раньше, чем на этом хосте вообще настроен Throne. Найдено вживую
  # 2026-10-19: ненадолго выставил здесь `true` вместо настройки на уровне
  # хоста, что сломало бы загрузку RubyMine на каждой будущей чистой
  # установке в момент первой полной сборки — перенесено в
  # hosts/demiurge/configuration.nix, единственный хост, где Throne сейчас
  # действительно работает. Новый хост включает это там же, как только
  # настроен ЕГО Throne (docs/INSTALL.md, шаг 5).
  #
  # lib.mkDefault, а не обычное присваивание — файл хоста, задающий здесь
  # `true` с тем же (обычным) приоритетом, иначе дал бы прямой конфликт
  # ("has conflicting definition values"), пойманный вживую
  # `nixos-rebuild dry-build` (а НЕ `nix flake check --no-build`, который
  # остался зелёным при том же конфликте — стоит запомнить: bool-опция,
  # заданная в двух местах, ловится dry-build, а одного check мало).
  desktopApps.rubymine.enable = lib.mkDefault false;

  # lib.mkDefault, чтобы хост мог это выключить (причина та же, что у rubymine выше).
  agentVm.enable = lib.mkDefault true;
  # Таймзона VM = таймзона exit-ноды прокси: трафик VM выходит через тот же
  # Throne, и браузер агента (Playwright) не должен показывать московское
  # время при финском IP. Задаётся здесь, а не чтением exitIdentity внутри
  # agent-vm.nix: тот модуль не должен зависеть от соседнего (ревью 2026-11-13).
  agentVm.timezone = lib.mkDefault config.exitIdentity.timezone;

  time.timeZone = "Europe/Moscow";
  i18n.defaultLocale = "ru_RU.UTF-8";

  # Нужно, потому что desktop-apps.nix тянет unfree-пакеты (RubyMine,
  # Chrome, VSCode, Postman), а allowUnfree = true во flake.nix
  # действует только на его собственный «свободный» экземпляр `pkgs`
  # (packages.${system}), но не на какой-либо вызов nixosSystem — см.
  # system-plan.md §2.
  nixpkgs.config.allowUnfree = true;

  # Пробел, найденный вживую репетицией mimir-vm-full: programs.zsh.enable
  # из modules/home/shell.nix (уровень home-manager) настраивает zsh, но не
  # регистрирует его в /etc/shells, а это нужно для users.users.<имя>.shell —
  # выставить это безвредно уже сейчас, даже пока реального пользователя нет,
  # и одной вещью меньше, о которой надо помнить при настоящей установке.
  programs.zsh.enable = true;

  # Пароля здесь нет намеренно (см. заголовок): bin/install-host запускает
  # `passwd <mainUser>` внутри только что установленной системы. mutableUsers
  # остаётся по умолчанию (true), так что этот пароль переживает последующие
  # пересборки. У root пароля нет вовсе — nixos-install --no-root-passwd —
  # администрирование через sudo из группы wheel.
  users.users.${user} = {
    isNormalUser = true;
    # networkmanager: управлять Wi-Fi без sudo (base.nix);
    # Группы `libvirtd` здесь НЕТ намеренно (ревью 2026-11-15): она равна
    # root без пароля -- qemu у libvirt работает от root
    # (virtualisation.libvirtd.qemu.runAsRoot = true по умолчанию), и любой
    # процесс пользователя мог подключить к виртуалке системный диск или
    # произвольный файл. Тот же класс, что сокет podman, закрытый 2026-11-13;
    # песочница Claude это перекрывала, а opencode на хосте, скрипты npm и
    # расширения IDE -- нет. Без группы действует штатная политика polkit
    # libvirt (org.libvirt.unix.manage, auth_admin_keep): при подключении к
    # qemu:///system (запуск virt-manager, `virsh` в терминале) спрашивается
    # пароль пользователя, ответ помнится несколько минут.
    # input: OSD Caps Lock в DMS читает устройства ввода. Иначе `dms setup`
    # сам запускает `sudo usermod -aG input` (DMS core/cmd/dms/commands_setup.go,
    # ensureInputGroup) — найдено вживую при репетиции в VM как внешне
    # зависшая настройка, ждущая пароль sudo, а императивный usermod всё
    # равно был бы отменён следующей пересборкой.
    extraGroups = [ "wheel" "networkmanager" "input" ];
    shell = pkgs.zsh;
  };

  home-manager.users.${user} = {
    imports = [
      ../modules/home/hyprland.nix
      ../modules/home/time-tracker.nix
      ../modules/home/neovim.nix
      ../modules/home/shell.nix
      ../modules/home/zellij.nix
      ../modules/home/ghostty.nix
      ../modules/home/yazi.nix
      ../modules/home/zoxide.nix
      ../modules/home/direnv.nix
      ../modules/home/mise.nix
      ../modules/home/calendar.nix
      ../modules/home/android.nix
      ../modules/home/opencode.nix
      ../modules/home/corp-ca-chrome.nix
    ];
    home.stateVersion = "24.05";
  };

  system.stateVersion = "24.05"; # как у всех остальных хостов этого репозитория
  };
}
