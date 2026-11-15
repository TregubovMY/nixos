# Вендорная копия собственного апстримного теста lanzaboote, байт в байт
# (nix/tests/lanzaboote/systemd-initrd.nix, за исключением этого русского
# заголовка) — этому файлу изменения не понадобились. common/lanzaboote.nix и
# common/image.nix ПОТРЕБОВАЛИ небольшой поправки глубины пути (см. комментарий
# в начале каждого), потому что эта вендорная копия на один уровень каталогов
# мельче собственного дерева апстрима. Остальные комментарии в вендорных
# файлах без русского текста -- апстримные, оставлены на английском.
#
# Источник: https://github.com/nix-community/lanzaboote
# Закреплённая ревизия (совпадает с input "lanzaboote" в flake.lock этого
# репозитория, разрешённым из ссылки "v1.1.0" — см. flake.nix):
#   7c9a54a7f87b4539ddbd8bda09a8a5f5f9361aa9
# Скачано: 2026-08-10.
#
# ЗАЧЕМ это существует / что это доказывает, а что НЕ доказывает («Check 1» из
# дизайн-документа, см. docs/superpowers/specs/2026-08-10-secure-boot-design.md
# "Two Checks, Not One Combined Test"):
#
# Это СОБСТВЕННАЯ тестовая архитектура апстрима — заранее собранный образ диска
# на systemd-repart (см. common/image.nix) с переменными аутентификации UEFI,
# записанными прямо на ESP для автоматической регистрации, загружаемый под OVMF с
# virtualisation.useSecureBoot = true. Он НЕ проходит через
# disko-luks-btrfs.nix этого репозитория (здесь вообще нет разметки disko, нет
# LUKS, нет btrfs) и НЕ импортирует secure-boot.nix (он сам задаёт
# boot.lanzaboote.* через common/lanzaboote.nix, используя тестовый fixture
# pkiBundle, собранный из fixtures/uefi-keys/, а не настоящий /var/lib/sbctl,
# сгенерированный sbctl). Эта комбинация — цепочка подписи Secure Boot поверх
# настоящей раскладки LUKS/btrfs у disko, за одну настоящую загрузку — это
# названный, принятый пробел для всего этого плана (см. "Risk profile" в
# дизайн-документе), а не то, что этот тест пытается покрыть.
#
# Что это ДОКАЗЫВАЕТ: Secure Boot работает вместе с
# boot.initrd.systemd.enable = true — именно тот выбор initrd, который делает
# boot.nix для запроса LUKS (собственная проверка disko-luks-btrfs-test.nix) —
# с использованием собственной проверенной тестовой машинерии апстрима,
# заново запущенной против версии lanzaboote, реально закреплённой здесь, а не
# принятой на веру из вторых рук.
# Композиция модулей между disko-luks-btrfs.nix и secure-boot.nix
# (Check 2) покрыта отдельно через hosts/test-secure-boot/.
{
  name = "lanzaboote-systemd-initrd";

  nodes.machine =
    { ... }:
    {
      imports = [ ./common/lanzaboote.nix ];

      # Наше отступление от апстримной копии (2026-11-15): здесь стояло
      # `boot.initrd.systemd.enable = true;`. В nixpkgs d5cc683 скриптовый
      # initrd удалён, опция даёт ошибку вычисления, а initrd на systemd --
      # единственный вариант, так что тест по-прежнему проверяет именно его.
    };

  testScript =
    { nodes, ... }:
    (import ./common/image-helper.nix { inherit (nodes) machine; })
    + ''
      machine.start()
      assert "Secure Boot: enabled (user)" in machine.succeed("bootctl status")
    '';
}
