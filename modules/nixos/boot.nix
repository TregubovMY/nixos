# Общий модуль загрузчика: systemd-boot + современный initrd на systemd.
# boot.initrd.systemd.enable нужен для работающего запроса разблокировки LUKS
# под systemd-boot в нынешнем NixOS и (по разделу Hibernate дизайн-документа)
# это тот же initrd, который на недавних версиях NixOS умеет автоматически
# определять устройство возобновления через переменные EFI. Отдельного
# модуля luks.nix нет: собственный модуль disko уже регистрирует оба
# контейнера LUKS (boot.initrd.luks.devices) из собственного описания в
# disko-luks-btrfs.nix -- здесь не осталось ничего специфичного для LUKS,
# что нужно настраивать.
{
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # boot.initrd.systemd.enable здесь БОЛЬШЕ НЕ задаётся (обновление nixpkgs
  # 2026-11-15, ревизия d5cc683): скриптовый initrd из NixOS удалён, initrd на
  # systemd -- единственный, а сама опция стала ошибкой вычисления ("no longer
  # has any effect; please remove it. Scripted initrd has been removed"). То,
  # ради чего она здесь стояла (запрос разблокировки LUKS, см. комментарии в
  # заголовке и в disko-luks-btrfs.nix), теперь гарантирует сам nixpkgs.

  # Ограничить число generations, которые остаются загрузочными пунктами
  # в меню systemd-boot -- без этого еженедельный nix.gc (nix-settings.nix)
  # чистит store, но старые ядра/initrd всё равно копятся на ESP, пока
  # жива их generation-ссылка, а ESP обычно маленький. Держит то же число,
  # что secure-boot.nix задаёт для lanzaboote-хостов.
  boot.loader.systemd-boot.configurationLimit = 5;
}
