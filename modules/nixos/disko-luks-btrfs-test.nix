# Простой (непараметризованный) конфиг disko, используемый ТОЛЬКО
# собственным VM-тестом disko makeDiskoTest (см. `checks.${system}.disko-luks-btrfs`
# во flake.nix и docs/superpowers/plans/2026-08-08-disk-boot-foundation.md,
# Task 3, а также docs/superpowers/specs/2026-08-08-disk-boot-foundation-design.md).
#
# НЕ используется ни одним хостом: hosts/mimir импортирует параметризованный
# modules/nixos/disko-luks-btrfs.nix напрямую, с настоящим интерактивным
# запросом парольной фразы LUKS, как при настоящей установке.
# Этот файл существует и отличается от того настоящего пути по двум причинам
# контракта, обнаруженным чтением закреплённого исходника disko
# (nix-community/disko, ревизия ff8702b4de27f72b4c78573dfb89ec74e36abdf1 по
# flake.lock, файлы lib/tests.nix и lib/types/luks.nix):
#
# 1. Аргумент `disko-config` у `makeDiskoTest` (lib/tests.nix) делает
#    `importedDiskoConfig = import disko-config;`, а затем, только если
#    результат -- функция, вызывает её как `importedDiskoConfig { inherit lib; }`
#    -- то есть может передать только `lib`, но никогда собственные
#    обязательные аргументы `device`/`swapSize` нашего модуля. Поэтому этот
#    файл фиксирует их значениями тестовой VM (device = "/dev/vda" -- диск,
#    который QEMU всегда даёт единственному «machine»-узлу NixOS VM-теста;
#    swapSize = "2G", достаточно мало для тестового диска, раскладка в
#    остальном та же) и отдаёт makeDiskoTest функцию вида
#    `{ lib, ... }: {...}`, которую он МОЖЕТ вызвать.
#
# 2. Автоматизированный шаг форматирования `machine.succeed(...)` в makeDiskoTest
#    выполняется без TTY, поэтому не может ответить на интерактивный запрос
#    парольной фразы LUKS от disko (disko-luks-btrfs.nix сознательно оставляет
#    оба контейнера LUKS на этом интерактивном значении по умолчанию для
#    настоящих установок). Проверено по lib/types/luks.nix: интерактивный
#    ввод включается по `config.askPassword`, которое истинно, когда не задан
#    ни `settings.keyFile`, ни `passwordFile`; в том же файле есть и
#    неинтерактивная лазейка `IN_DISKO_TEST`, но grep по всему закреплённому
#    чекауту показывает, что её экспортирует только путь
#    lib/make-disk-image.nix у disko, а НЕ makeDiskoTest -- так что здесь
#    она не помогает. Вместо этого оба контейнера LUKS получают здесь
#    `settings.keyFile = "/tmp/secret.key"`, который собственная обвязка
#    makeDiskoTest заполняет автоматически: при форматировании через
#    `machine.succeed("echo -n 'secretsecret' > /tmp/secret.key")`, а для
#    перезагрузки после установки -- через `boot.initrd.secrets` (используется,
#    потому что boot.nix задаёт `boot.initrd.systemd.enable = true`) -- тот же
#    механизм, что использует собственный пример теста disko
#    tests/luks-btrfs-raid.nix.
{ lib, ... }:
let
  base = import ./disko-luks-btrfs.nix { device = "/dev/vda"; swapSize = "2G"; };
  # Применяется одинаково к обоим контейнерам LUKS ниже через recursiveUpdate,
  # который сливает вложенные attrset'ы, а не заменяет их целиком -- так что
  # это только добавляет `keyFile` рядом с уже имеющимся у каждого контейнера
  # `settings.allowDiscards = true` и оставляет вложенный на уровень глубже
  # `content` для swap/btrfs нетронутым.
  testKeyFile = {
    settings.keyFile = "/tmp/secret.key";
  };
in
lib.recursiveUpdate base {
  disko.devices.disk.main.content.partitions = {
    cryptswap.content = testKeyFile;
    cryptroot.content = testKeyFile;
  };
}
