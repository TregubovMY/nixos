# Базовый системный слой, system-plan.md §5.1: всё, что нужно ноутбуку,
# чтобы им можно было пользоваться сразу после первой загрузки, ещё до
# десктопных/dev-модулей.
#
# Найдено недостающим при подготовке hosts/mimir к настоящей установке
# (2026-10-05): §5.1 перечислял networkmanager / bluez+blueman / базовые
# CLI-утилиты, но ни один модуль их не включал. `nix eval` для
# mimir-vm-full показал networking.networkmanager.enable = false —
# репетиции в VM этого не заметили, потому что проводной virtio-адаптер
# QEMU работает с dhcpcd по умолчанию. На настоящем железе это значит, что
# после установки нет Wi-Fi.
{ config, lib, pkgs, ... }:
let
  vpnDns = config.workVpnDns;
in
{
  # DNS рабочего VPN (см. комментарий у dispatcher ниже). Сами значения --
  # адрес сервера и домены -- задаются в локальных настройках
  # (local.example/default.nix), в git их нет.
  options.workVpnDns = {
    server = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "10.0.0.1";
      description = "DNS server reachable only through the work VPN; null = no split DNS.";
    };
    domains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "acme.example" "local" ];
      description = "Domains resolved through that server (routing domains on the VPN link).";
    };
  };

  config = {
  # NetworkManager, а не голый wpa_supplicant (networking.wireless):
  # профили Wi-Fi через nmcli/nmtui и собственный сетевой виджет DMS,
  # который общается с NetworkManager по D-Bus. Пароли Wi-Fi лежат в
  # профилях NM (таблица в system-plan.md §6).
  networking.networkmanager.enable = true;
  # Рабочий VPN — OpenVPN (2026-10-06): плагин NM позволяет один раз
  # импортировать файл .ovpn (`nmcli connection import type openvpn file work.ovpn`)
  # и переключать его как любое подключение, в том числе из сетевого меню
  # DMS. Уживается с TUN-режимом Throne, только если маршрутизация Throne
  # отправляет рабочие подсети и домены работодателя в "direct" (README, «Прокси и
  # рабочий VPN»).
  networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];

  # Корпоративный DNS (workVpnDns.server) нужен только для доменов
  # работодателя (workVpnDns.domains). Раньше он вставлялся первым
  # глобально (networkmanager.insertNameservers) -- тогда ВСЕ запросы шли на
  # корпоративный сервер напрямую, мимо туннеля Throne (утечка DNS, 2026-11-10).
  # Теперь dispatcher ниже при подъёме ЛЮБОГО VPN NetworkManager (по типу, не по имени профиля) вешает сервер на
  # его линк как routing-домены (~<домен>): systemd-resolved шлёт на
  # него только эти имена, всё остальное идёт обычным путём (через Throne).
  # Dispatcher, а не `nmcli con mod`: профиль .ovpn импортируется руками и
  # живёт вне Nix, а скрипт переживает его переимпорт. Скрипт срабатывает
  # после того, как NM сам прописал DNS линка, и перезаписывает его.
  # `~local` -- по просьбе пользователя (внутренние *.local); при этом
  # mDNS-имена *.local, пока VPN поднят, резолвятся через этот сервер.
  #
  # IPv6 выключен: туннель Throne только IPv4, а IPv6 пошёл бы мимо него и
  # выдал бы реальный адрес.
  networking.enableIPv6 = false;

  # mDNS/LLMNR выключены глобально (2026-11-11). Пока VPN не поднят, `.local`
  # (внутренние сервисы работодателя) перехватывал mDNS: systemd-resolved
  # шлёт имена `*.local` только в mDNS и не отправляет их на обычный DNS, если
  # нет routing-домена `~local`. В итоге `curl` по системному резолверу давал
  # "Resolving timed out", а браузер работал -- у него `socks_remote_dns`,
  # то есть имя резолвит сама прокси Throne. Без mDNS `.local` идёт обычным
  # путём (default-route DNS Throne, как и всё прочее), проверено живьём.
  # Заодно mDNS/LLMNR не светят имя хоста в локальной сети -- это в духе
  # правдоподобности прокси. Цена: не работают имена вида `printer.local` из
  # mDNS; если понадобятся -- включать точечно на линке (`resolvectl mdns`).
  services.resolved.settings.Resolve = {
    MulticastDNS = "no";
    LLMNR = "no";
  };

  networking.networkmanager.dispatcherScripts = lib.optional (vpnDns.server != null) {
    type = "basic";
    source = pkgs.writeShellScript "work-vpn-dns" ''
      # Событие vpn-up приходит только от VPN-плагинов NM (для OpenVPN из
      # nmcli import и для любых других), поэтому имя профиля не важно.
      # Throne TUN сюда не попадает: его интерфейс NM не ведёт.
      # VPN_IP_IFACE -- сам туннельный интерфейс (tun0); DEVICE_IFACE при
      # vpn-up это нижележащее устройство (Ethernet/Wi-Fi), а DNS нужен на tun.
      [ "$2" = "vpn-up" ] && [ -n "$VPN_IP_IFACE" ] || exit 0
      ${pkgs.systemd}/bin/resolvectl dns "$VPN_IP_IFACE" ${lib.escapeShellArg vpnDns.server}
      ${pkgs.systemd}/bin/resolvectl domain "$VPN_IP_IFACE" ${lib.escapeShellArgs (map (d: "~${d}") vpnDns.domains)}
    '';
  };

  # nixos-facter (hosts/mimir, hardware.facter.reportPath) включает dhcpcd
  # для каждого найденного интерфейса через networking.interfaces.<n>.useDHCP
  # (nixpkgs nixos/modules/hardware/facter/networking/default.nix). Когда
  # интерфейсами управляет NetworkManager, это второй DHCP-клиент, дерущийся
  # с ним, поэтому часть facter про DHCP здесь выключена. Опция существует,
  # использует ли хост facter на деле или нет (модуль facter всегда входит
  # в список модулей nixpkgs), так что это безопасно везде.
  hardware.facter.detected.dhcp.enable = false;

  # Сам Bluetooth включается facter'ом, когда в отчёте есть bluetooth-
  # контроллер (facter/bluetooth.nix). blueman раньше был GUI для него (§5.1
  # объясняет, почему blueman, а не overskride) — убран 2026-10-19, замечен
  # вживую как дубликат: blueman.enable ещё и безусловно запускает
  # blueman-applet (модуль services.blueman в NixOS ставит запись в
  # /etc/xdg/autostart), то есть вторую иконку/меню Bluetooth в трее рядом
  # с собственным в DMS, где он уже полноценный (Services/BluetoothService.qml,
  # Modals/BluetoothPairingModal.qml,
  # Modules/ControlCenter/Details/BluetoothDetail.qml — проверен реальный
  # QML DMS, а не предположено) — тот же шаблон «DMS заменяет отдельный
  # GUI», уже применённый к waybar/mako/hyprlock/hyprpolkitagent в
  # modules/nixos/hyprland.nix. Сам bluetoothd (hardware.bluetooth, задаётся
  # facter) не тронут — DMS нужен работающий демон, с которым говорить по
  # D-Bus, только без отдельного апплета/GUI blueman поверх него.

  # Уровень батареи и профили питания для панели DMS (она читает оба по
  # D-Bus). power-profiles-daemon, а не TLP: они конфликтуют, а
  # power-profiles-daemon — то, что десктопные шеллы, включая DMS, умеют
  # переключать из интерфейса.
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  # Обновления прошивок (BIOS/EC/SSD) через LVFS: `fwupdmgr refresh &&
  # fwupdmgr update`. Важно для ноутбука, в простое ничего не стоит.
  services.fwupd.enable = true;

  # §5.1 базовые CLI. ripgrep/fd/git приходят и с модулем neovim из
  # home-manager для пользователя, но и здесь им место: они должны работать
  # для root и в аварийной сессии TTY без home-manager.
  environment.systemPackages = with pkgs; [
    git
    curl
    wget
    htop
    btop
    ripgrep
    fd
    fzf
    jq
    # YAML/TOML/XML из шелла (`yq '.a.b' f.yaml`, `yq -o json`): агенты
    # без него пытались `python3 -c 'import yaml'` и падали (2026-11-12).
    # Это Go-версия (mikefarah), не python-обёртка над jq с тем же именем.
    yq-go
    tree
    unzip
    # `unzip` распаковывает, но не упаковывает: для создания архивов нужен
    # отдельный `zip` (Info-ZIP, отдельный пакет в nixpkgs).
    zip
    # Работа с архивами и русскими кодировками имён/содержимого файлов
    # (запрошено 2026-12-29: Windows-архивы ZIP с CP866/CP1251 ломают имена):
    # - unar (The Unarchiver): автоопределение CP866/CP1251/KOI8-R при
    #   распаковке ZIP/RAR/7z (`unar archive.zip` / `unar -e CP866 ...`);
    # - _7zz: современный официальный 7-Zip (замена устаревшего p7zip;
    #   file-roller 43+ использует 7zz нативно; в CLI: `7zz x -mcp=866 ...`);
    # - unrar: распаковка RAR для file-roller и CLI (unfree уже разрешён);
    # - convmv: перекодировка уже поломанных имён файлов на диске в UTF-8;
    # - enca: определение и перекодировка русских текстовых файлов (`enconv`).
    unar
    _7zz
    unrar
    convmv
    enca
    gnupg
    # CLI для разовой работы с сертификатами и генерации случайных значений.
    openssl.bin
    # psql для хостового Postgres-контейнера (modules/nixos/dev-databases.nix,
    # 127.0.0.1:5432, роль postgres без пароля): сам контейнер клиента на
    # хост не отдаёт. Версия клиента выше или равна серверной (16) -- psql
    # обратно совместим, обратное не гарантировано.
    postgresql
  ];
  };
}
