# Secure Boot через lanzaboote — отдельный модуль от boot.nix, НЕ
# импортируется вместе с ним: хосты, которым нужен Secure Boot, импортируют
# этот модуль ВМЕСТО boot.nix (как hosts/mimir), потому что lanzaboote
# ЗАМЕНЯЕТ systemd-boot, а не накладывается поверх него (его документация
# требует boot.loader.systemd-boot.enable = lib.mkForce false вместе с
# boot.lanzaboote.enable = true). Хосты без Secure Boot по-прежнему
# импортируют обычный boot.nix без изменений.
#
# Раз этот модуль целиком заменяет boot.nix на хостах, которые его
# используют, он обязан нести и ОСТАЛЬНЫЕ настройки boot.nix, а не только
# замену загрузчика — иначе хост с Secure Boot молча их теряет. Финальное
# ревью всей ветки (2026-08-10) поймало, что изначально этот файл только
# принудительно отключал systemd-boot и включал lanzaboote, не задавая
# boot.initrd.systemd.enable. На test-secure-boot это всё равно
# вычислялось в `true`, но лишь потому, что нынешний nixpkgs по умолчанию
# ставит его в true (nixos/modules/system/boot/systemd/initrd.nix) —
# апстримное значение по умолчанию, которое меняли и могут поменять снова, а
# не то, на что этому репозиторию стоит молча полагаться.
# boot.initrd.systemd.enable здесь критичен: на нём построен дизайн запроса
# LUKS в disko-luks-btrfs.nix (см. тот файл), и именно этот выбор initrd
# репозиторий заявляет (в README.md/system-plan.md/заголовке вендорного
# теста), что Проверка 1 (docs/superpowers/specs/2026-08-10-secure-boot-design.md)
# доказывает работу Secure Boot с ним — утверждение, которое до этого
# исправления было верным лишь случайно.
{ lib, pkgs, ... }:
{
  boot.loader.systemd-boot.enable = lib.mkForce false;
  # boot.initrd.systemd.enable здесь БОЛЬШЕ НЕ задаётся (обновление nixpkgs
  # 2026-11-15, ревизия d5cc683): скриптовый initrd из NixOS удалён, initrd на
  # systemd -- единственный, а сама опция стала ошибкой вычисления ("no longer
  # has any effect; please remove it. Scripted initrd has been removed"). То,
  # ради чего она здесь стояла (запрос разблокировки LUKS, см. комментарии в
  # заголовке и в disko-luks-btrfs.nix), теперь гарантирует сам nixpkgs.
  # Сегодня для lanzaboote это ни на что не влияет (он сам ставит подписанный
  # загрузчик через boot.loader.external, а не вызывая bootctl/efibootmgr,
  # так что на хосте с lanzaboote это никто не читает — проверено по
  # собственному исходнику lanzaboote, rust/tool/systemd/src/install.rs) —
  # оставлено ради паритета с boot.nix и с документированной формой
  # конфига самого апстрима lanzaboote, на случай, если это изменится.
  boot.loader.efi.canTouchEfiVariables = true;
  boot.lanzaboote = {
    enable = true;
    # /var/lib/sbctl — нынешний рекомендуемый lanzaboote путь pkiBundle (а не
    # /etc/secureboot, это устаревшее/мигрируемое расположение) — см.
    # https://github.com/nix-community/lanzaboote/blob/master/docs/getting-started/prepare-your-system.md
    # Настоящая генерация ключей (sbctl create-keys) происходит только на
    # настоящей машине, во время настоящей установки — этот репозиторий
    # никогда не генерирует и не коммитит ключи Secure Boot; это корень
    # доверия машины, права только у root, аналог закрытого ключа CA.
    pkiBundle = "/var/lib/sbctl";
    # boot.loader.systemd-boot.configurationLimit (настройка из boot.nix) здесь
    # не действует -- сам systemd-boot принудительно отключён выше, а
    # lanzaboote ставит собственный подписанный загрузчик через
    # boot.loader.external, не вызывая bootctl (та же категория «проверено по
    # собственному исходнику lanzaboote», что и комментарий про
    # canTouchEfiVariables в этом файле). Реально ограничивает, сколько
    # старых подписанных ядер/initrd копится на ESP, его собственный
    # configurationLimit -- задан явно, а не через значение по умолчанию
    # (которое просто читает значение недействующей опции systemd-boot,
    # подтверждено по собственному nix/modules/lanzaboote.nix lanzaboote).
    # То же число, что в boot.nix.
    configurationLimit = 5;
  };
  environment.systemPackages = [ pkgs.sbctl ]; # для шага `sbctl
    # create-keys`/`sbctl enroll-keys` при настоящей установке — совпадает с
    # собственным getting-started конфигом апстрима, а список базовых пакетов
    # в system-plan.md §5.1 уже называет sbctl (иначе модуля пакетов, который
    # его на деле предоставил бы, пока нет)
}
