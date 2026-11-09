# Раскладка диска, общая для каждой машины (GPT: ESP + LUKS swap + LUKS btrfs,
# modules/nixos/disko-luks-btrfs.nix). Используется двумя способами:
#
# 1. bin/install-host запускает disko на этом файле и передаёт настоящие
#    значения в командной строке: `--argstr device /dev/nvme0n1` (выбирается
#    на машине, здесь никогда не угадывается) и `--argstr swapSize <RAM+2G>`
#    (swap должен вмещать всю RAM для гибернации, а машины различаются --
#    фиксированные 34G впустую тратили 34 из 60 ГБ при репетиции в VM,
#    2026-10-06).
# 2. hosts/common.nix импортирует его как модуль NixOS. Аргументы модуля не
#    содержат ни того, ни другого значения, поэтому применяются умолчания --
#    безвредно: сгенерированные disko записи fileSystems/LUKS указывают на
#    /dev/disk/by-partlabel/disk-main-*, а не на устройство или размеры.
#    Значение device по умолчанию -- несуществующий путь, чтобы запуск disko
#    без --argstr падал громко, а не стирал диск.
{ device ? "/dev/disk/by-id/PASS-DEVICE-VIA-ARGSTR", swapSize ? "34G", ... }:
import ../modules/nixos/disko-luks-btrfs.nix {
  inherit device swapSize;
}
