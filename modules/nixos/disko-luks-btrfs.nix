# Параметризованная раскладка диска disko: GPT -> ESP -> два контейнера LUKS2
# (root: btrfs с подтомами root/home/nix; swap: отдельный раздел, а НЕ
# swap-файл в подтоме btrfs). Полное обоснование разделения на два
# контейнера (против swap как подтома) и механизма resumeDevice ниже:
# docs/superpowers/specs/2026-08-08-disk-boot-foundation-design.md,
# разделы "Disk Architecture" и "Hibernate". Коротко: у восстановления
# после гибернации из swap-файла на btrfs реально есть история поломок при
# boot.initrd.systemd.enable (проблема nixpkgs #213122); отдельный раздел
# swap в обёртке LUKS с собственным флагом disko `resumeDevice = true`
# обходит весь этот класс ошибок.
#
# `device` и `swapSize` — параметры (а не зашитые значения), чтобы один и
# тот же модуль использовали и VM-проверка disko (disko-luks-btrfs-test.nix,
# device = "/dev/vda", маленький swap), и настоящий hosts/mimir/ (device
# передаётся при установке через bin/install-host, swapSize = "34G" под
# число из старого .trash/disko.nix — поправить, если реальный объём RAM у
# mimir другой, ведь для гибернации нужно swap >= RAM).
{ device, swapSize ? "34G" }:
{
  disko.devices = {
    disk = {
      main = {
        inherit device;
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            # Явный `priority` у каждого раздела (не полагаясь на порядок
            # сортировки имён атрибутов) по собственной документации disko
            # по миграции (docs/table-to-gpt.md): новая раскладка
            # `type = "gpt"` использует `priority`, чтобы определить
            # реальный номер/порядок раздела, а не порядок объявления или имя
            # ключа. cryptswap получает фиксированный размер и priority 2,
            # чтобы быть выделенным ДО того, как cryptroot займёт остаток
            # через `size = "100%"` с priority 3.
            ESP = {
              priority = 1;
              size = "1024M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [ "umask=0077" ];
              };
            };
            cryptswap = {
              priority = 2;
              size = swapSize;
              content = {
                type = "luks";
                name = "cryptswap";
                # allowDiscards = true позволяет TRIM проходить через dm-crypt
                # к нижележащему SSD, а не блокироваться (как по умолчанию в
                # dm-crypt). Хорошо для износа/производительности SSD, но
                # это реальный, заявленный компромисс: man-страница самого
                # cryptsetup (cryptsetup-open(8), --allow-discards)
                # предупреждает, что любой с доступом к сырому
                # зашифрованному устройству может видеть, какие блоки
                # заняты, а какие обрезаны как свободные, то есть
                # раскрывается примерная занятость/шаблон использования
                # открытых данных, несмотря на «зашифрованный» диск. Принято
                # здесь, потому что это личный ноутбук на SSD, а не
                # устройство с высокой моделью угроз. Действует также при
                # *каждой* загрузке, а не только при форматировании disko --
                # disko передаёт это прямо в
                # `boot.initrd.luks.devices.<имя>.allowDiscards` (см. `_config`
                # в lib/types/luks.nix у disko), так что это постоянное
                # свойство загруженной системы во время работы, а не
                # разовый флаг форматирования.
                settings.allowDiscards = true;
                # Ни settings.keyFile, ни randomEncryption: это должен быть
                # контейнер LUKS с фиксированной парольной фразой, а не
                # шифрование swap со случайным ключом от disko --
                # randomEncryption делает гибернацию просто невозможной
                # (подтверждено проблемой disko #604 и страницей Swap на вики
                # NixOS: ключ не переживает перезагрузку, поэтому образ
                # гибернации, записанный под одним случайным ключом, никогда
                # нельзя прочитать обратно). По умолчанию интерактивный запрос
                # парольной фразы (passwordFile здесь не задан) -- при
                # настоящей установке нужно использовать ТУ ЖЕ парольную
                # фразу, что и у cryptroot ниже, см. Global Constraints в
                # docs/superpowers/plans/2026-08-08-disk-boot-foundation.md.
                content = {
                  type = "swap";
                  resumeDevice = true; # собственный флаг disko: задаёт
                    # boot.resumeDevice этим (расшифрованным, отображённым)
                    # устройством декларативно — см. lib/types/swap.nix у disko.
                };
              };
            };
            cryptroot = {
              priority = 3;
              size = "100%";
              content = {
                type = "luks";
                name = "cryptroot";
                # Тот же компромисс allowDiscards, что и у cryptswap выше
                # (износ/производительность SSD против раскрытия шаблонов
                # занятых и свободных блоков любому с доступом к сырому
                # устройству, по cryptsetup(8); а также постоянное свойство
                # при каждой загрузке через
                # boot.initrd.luks.devices.cryptroot.allowDiscards, а не
                # только флаг на момент форматирования) -- полное
                # обоснование в комментарии там, здесь не повторяется, чтобы
                # две копии одного и того же объяснения не расходились.
                settings.allowDiscards = true;
                content = {
                  type = "btrfs";
                  extraArgs = [ "-f" ];
                  subvolumes = {
                    "/root" = {
                      mountpoint = "/";
                      mountOptions = [ "compress=zstd" "noatime" ];
                    };
                    "/home" = {
                      mountpoint = "/home";
                      mountOptions = [ "compress=zstd" "noatime" ];
                    };
                    "/nix" = {
                      mountpoint = "/nix";
                      mountOptions = [ "compress=zstd" "noatime" ];
                    };
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
