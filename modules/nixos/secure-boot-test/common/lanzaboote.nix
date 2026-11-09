# Вендорено из nix/tests/lanzaboote/common/lanzaboote.nix в lanzaboote
# (закреплённая ревизия 7c9a54a7f87b4539ddbd8bda09a8a5f5f9361aa9, совпадает с
# flake.lock этого репозитория — полное описание происхождения см. в
# ../systemd-initrd.nix).
#
# ОДНО намеренное отличие от апстрима: ссылки `../../fixtures/uefi-keys` ниже
# здесь имеют вид `../fixtures/uefi-keys` (на один `..` меньше). Дерево
# апстрима -- nix/tests/{lanzaboote/common/*.nix, fixtures/}: два уровня от
# common/ вверх до каталога tests/, под которым лежит fixtures/. Эта вендорная
# копия сплющивает этот один уровень (нет отдельной папки-обёртки
# "lanzaboote/" под secure-boot-test/), поэтому fixtures/ здесь всего на один
# уровень выше common/. Содержимое в остальном не изменено.
#
# `pkiBundle = "/var/lib/lanzaboote-test-fixture"` ниже -- путь ТОЛЬКО ДЛЯ
# ТЕСТА, намеренно отличный от настоящего `pkiBundle = "/var/lib/sbctl"` в
# secure-boot.nix — этот тест зашивает одноразовые/публичные тестовые ключи
# (fixtures/uefi-keys/, собственная опубликованная апстримом тестовая PKI, не
# секреты) через systemd-tmpfiles, тогда как настоящий модуль ожидает, что
# `sbctl create-keys` заполнит /var/lib/sbctl на настоящей машине во время
# установки. Не объединять эти два пути.
{ config, lib, ... }:

let
  pkiBundle = "/var/lib/lanzaboote-test-fixture";
in
{
  imports = [ ./image.nix ];

  options.lanzabooteTest = {
    keyFixture = lib.mkEnableOption "pkiBundle fixture baked into the image" // {
      # Раньше по умолчанию принимало `config.virtualisation.useSecureBoot`, но
      # эту опцию убрали из nixpkgs между нашими пинами от 2026-08-07 и
      # 2026-10-15 ("The default OVMF now always supports Secure Boot."), то есть
      # условие, которое она читала, теперь безусловно истинно -- тот же разрыв
      # между вендорной копией и пином апстрима, что у ../common/image.nix.
      default = true;
    };

    persistentRoot = lib.mkEnableOption "a persistent root filesystem";
  };

  config = {
    systemd.tmpfiles.settings = lib.mkIf config.lanzabooteTest.keyFixture {
      "10-sbctl"."${pkiBundle}".L = {
        argument = "${../fixtures/uefi-keys}";
      };
    };

    boot = {
      loader.timeout = 0;
      loader.efi.canTouchEfiVariables = true;

      lanzaboote = {
        enable = true;
        logLevel = "debug";
        pkiBundle = lib.mkDefault pkiBundle;
      };
    };
  };
}
