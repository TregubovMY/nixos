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
{ config, pkgs, ... }:
{
  # NetworkManager, а не голый wpa_supplicant (networking.wireless):
  # профили Wi-Fi через nmcli/nmtui и собственный сетевой виджет DMS,
  # который общается с NetworkManager по D-Bus. Пароли Wi-Fi лежат в
  # профилях NM (таблица в system-plan.md §6).
  networking.networkmanager.enable = true;
  # Рабочий VPN — OpenVPN (2026-10-06): плагин NM позволяет один раз
  # импортировать файл .ovpn (`nmcli connection import type openvpn file work.ovpn`)
  # и переключать его как любое подключение, в том числе из сетевого меню
  # DMS. Уживается с TUN-режимом Throne, только если маршрутизация Throne
  # отправляет рабочие подсети и *.rnds.pro в "direct" (README, «Прокси и
  # рабочий VPN»).
  networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];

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
    tree
    unzip
    # `unzip` распаковывает, но не упаковывает: для создания архивов нужен
    # отдельный `zip` (Info-ZIP, отдельный пакет в nixpkgs).
    zip
    gnupg
    # psql для хостового Postgres-контейнера (modules/nixos/dev-databases.nix,
    # 127.0.0.1:5432, роль postgres без пароля): сам контейнер клиента на
    # хост не отдаёт. Версия клиента выше или равна серверной (16) -- psql
    # обратно совместим, обратное не гарантировано.
    postgresql
  ];
}
