{
  # Хосты (nixosConfigurations.*), VM-проверки разметки диска и подписи
  # Secure Boot, а также дешёвая проверка скриптов из bin/.
  # Одноразовые хосты под отдельные модули (test-*, mimir-vm-*) удалены
  # 2026-10-06: .#mimir собирает все модули, так что `nix flake check
  # --no-build`, вычисляющий его, покрывает то же самое; настоящая
  # репетиция установки теперь — bin/install-host против .#mimir в VM
  # (docs/INSTALL.md). История этих хостов — в git.
  #
  # sops-nix намеренно НЕ входит в inputs (какое-то время был — ради
  # единственного секрета, GPG-ключа): system-plan.md §7 перенёс и этот
  # секрет в Bitwarden, туда же, где уже лежат SSH-ключи и конфиг прокси
  # Throne (§6/§7): ничему в реальном списке секретов этого репозитория не
  # нужно существовать до сетевого логина/разблокировки Bitwarden, а это
  # была последняя причина держать здесь sops-nix. Полное описание —
  # system-plan.md §6.
  description = "NixOS for mimir: disko+LUKS, Secure Boot, Hyprland+DMS, home-manager, agent microVM (see system-plan.md)";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  inputs.disko = {
    url = "github:nix-community/disko";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.lanzaboote = {
    url = "github:nix-community/lanzaboote/v1.1.0";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # ВАЖНО при обновлении этого input: modules/nixos/secure-boot-test/ —
  # ВЕНДОРНЫЙ (скопированный, а не подключённый вживую) снимок собственного
  # апстрим-теста lanzaboote на ревизии, в которую этот input разрешается
  # прямо сейчас. Обновление `lanzaboote` здесь НЕ обновляет вендорную копию
  # — после любого обновления перенесите её заново из nix/tests/lanzaboote/
  # новой ревизии и перезапустите `nix flake check -L`
  # (checks.${system}.secure-boot-signing), иначе проверка тихо уедет в
  # тестирование устаревших заготовок против более нового модуля.
  inputs.home-manager = {
    url = "github:nix-community/home-manager";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # DankMaterialShell (десктоп-шелл на Quickshell) — целиком заменяет
  # waybar/mako/hyprlock/hypridle/fuzzel, полное «почему» — в комментарии в
  # начале modules/home/hyprland.nix.
  # `inputs.nixpkgs.follows` здесь влияет только на СОБСТВЕННЫЕ выходы
  # flake'а DMS (packages/devShells, которые мы не используем) —
  # nixosModules/homeModules, которые мы реально импортируем, собирают
  # dms-shell из исходников с ТЕМИ pkgs, что им передаёт наша модульная
  # система (подтверждено чтением обвязки `mkModuleWithDmsPkgs pkgs` в
  # distro/nix/{nixos,home}.nix), то есть в любом случае с закреплённым
  # nixpkgs этого репозитория — .follows нужен лишь для порядка в lock-файле,
  # на саму сборку он не влияет.
  inputs.dank-material-shell = {
    # Закреплён на явном коммите (через `git ls-remote`, HEAD master на
    # момент добавления), а не на голой ветке: REST API GitHub (им
    # разрешается голый `github:owner/repo` в коммит) на момент написания
    # отвечал 403 из-за лимита запросов с этой сети; явная ревизия вовсе
    # обходит этот шаг разрешения.
    url = "github:AvengeMedia/DankMaterialShell/7974887295d2691fba5f885a899c3f8ba7ef59dd";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # DankCalendar (AvengeMedia/dankcalendar, MIT): отдельный календарь с
  # аккаунтами Google/Microsoft/CalDAV, фоновой синхронизацией и нативными
  # напоминаниями о событиях, отображается внутри панели DMS (календарный
  # бэкенд "dankcal" в DMS общается с его сокетом). Запрошен 2026-10-06
  # ради уведомлений Google Calendar. В nixpkgs влит 2026-09-25 (PR
  # #556440), но наш пин nixpkgs старше, поэтому берём из собственного flake
  # апстрима вместо полного обновления nixpkgs — тот же приём, что и для
  # dank-material-shell выше, закреплён на явном коммите. Собирается с нашим
  # nixpkgs (нужен Go >= 1.26.4; у нас 1.26.5). Его собственный input
  # dank-qml-common НЕ заставляем следовать за DMS: им могут быть нужны
  # разные ревизии этой библиотеки.
  inputs.dank-calendar = {
    url = "github:AvengeMedia/dankcalendar/7f72bd70d1cd5182b5514fec7562955dcaeaab04";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # microvm.nix (astro/microvm.nix): запускает гостей NixOS как microVM на
  # qemu/KVM под systemd (microvm@<имя>.service). Используется в
  # modules/nixos/agent-vm.nix для VM агентов со своим ядром и Docker
  # (дизайн: docs/superpowers/specs/2026-10-30-agent-vm-design.md).
  # Импортируется только его ХОСТОВЫЙ модуль (ниже); гостевая сторона
  # подтягивается через `microvm.vms.<имя>.config`. Следует за веткой по
  # умолчанию, как disko: `nix flake update microvm` — отдельный коммит
  # вместе с flake.lock.
  inputs.microvm = {
    url = "github:astro/microvm.nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # A local checkout can replace the bundled VM during migration.
  inputs.agent-vm.follows = "microvm";

  # Локальные настройки человека/организации, которых в git НЕТ: идентичность
  # git, корпоративные CA, DNS рабочего VPN, исключения прокси agent-vm,
  # конфиг opencode, какие папки монтировать в VM (2026-11-13, просьба:
  # «репа по максимуму независимая», значения -- из Bitwarden).
  # По умолчанию -- пустая заготовка ./local.example (с ней репозиторий
  # вычисляется и собирается у кого угодно). На своей машине настоящий
  # каталог лежит в ~/.config/nixos-local (secure note в Bitwarden, README
  # «Секреты») и подставляется при сборке:
  #   --override-input local path:$HOME/.config/nixos-local
  # Makefile делает это сам (`make check/dry/switch`), bin/install-host тоже.
  # Почему input, а не файл из .gitignore или --impure: неотслеживаемые файлы
  # flake не видит вовсе, а --impure снимает чистоту со всего вычисления;
  # override-input оставляет его чистым и не трогает flake.lock.
  # Каталог копируется в /nix/store (читается всеми): СЕКРЕТОВ в нём быть не
  # должно, только имена/адреса. Забытый override виден сразу -- hosts/common.nix
  # печатает предупреждение, пока подключена заготовка.
  inputs.local = {
    url = "path:./local.example";
    flake = false;
  };

  outputs =
    { self, nixpkgs, disko, lanzaboote, home-manager, dank-material-shell, dank-calendar, microvm, agent-vm, local, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        # Этот экземпляр pkgs нужен только проверкам ниже (checks.*); хосты
        # получают allowUnfree отдельно, в hosts/common.nix.
        config.allowUnfree = true;
      };
    in
    {
      # Машины: каждая hosts/<имя>/ с configuration.nix становится
      # nixosConfigurations.<имя> (общая часть — hosts/common.nix, отчёт о
      # железе — hosts/<имя>/facter.json). Новая машина — это новая папка;
      # bin/install-host создаёт её при первой установке.
      nixosConfigurations =
        let
          hostNames = builtins.filter
            (n: builtins.pathExists (./hosts + "/${n}/configuration.nix"))
            (builtins.attrNames (nixpkgs.lib.filterAttrs (_: t: t == "directory") (builtins.readDir ./hosts)));
          mkHost = name: nixpkgs.lib.nixosSystem {
            inherit system;
            # localInput -- путь к каталогу локальных настроек в store (см.
            # inputs.local): модулям он нужен, чтобы взять оттуда необязательные
            # файлы (opencode.json).
            specialArgs = { localInput = local; };
            modules = [
              (local + "/default.nix")
              disko.nixosModules.disko
              lanzaboote.nixosModules.lanzaboote
              home-manager.nixosModules.home-manager
              (agent-vm.nixosModules.agent-vm or {
                imports = [ microvm.nixosModules.host ./modules/nixos/agent-vm.nix ];
              })
              dank-material-shell.nixosModules.default
              # Опции home-manager у DMS и DankCalendar существуют, только
              # если их homeModules подмешаны через sharedModules, а одного
              # импорта nixosModules выше мало (найдено вживую).
              {
                home-manager.sharedModules = [
                  dank-material-shell.homeModules.default
                  dank-calendar.homeModules.default
                ];
              }
              (./hosts + "/${name}/configuration.nix")
            ];
          };
        in
        nixpkgs.lib.genAttrs hostNames mkHost;

      # Настоящая, функциональная проверка (а не просто eval) дисковой/boot-
      # основы: разблокировка LUKS, подтома btrfs и вложенность
      # LUKS->swap->resumeDevice, которую дизайн-документ отметил как не
      # проверенную закоммиченным примером. Использует готовый VM-тестовый
      # помощник самого disko (disko.lib.testLib.makeDiskoTest; почему здесь
      # нужен отдельный простой конфиг, а не прямая ссылка на
      # параметризованный модуль — в заголовке disko-luks-btrfs-test.nix)
      # вместо написания сырого NixOS VM-теста с нуля, по правилу CLAUDE.md
      # «сначала искать готовые решения». Запускается через
      # `nix flake check -L` — см. docs/superpowers/plans/
      # 2026-08-08-disk-boot-foundation.md, Task 3.
      checks.${system} = {
        disko-luks-btrfs = disko.lib.testLib.makeDiskoTest {
          inherit pkgs;
          name = "disko-luks-btrfs";
          disko-config = ./modules/nixos/disko-luks-btrfs-test.nix;
          extraTestScript = ''
            # Оба контейнера LUKS действительно существуют и это настоящий
            # LUKS (не открытый текст, не randomEncryption для swap):
            machine.succeed("cryptsetup isLuks /dev/vda2")
            machine.succeed("cryptsetup isLuks /dev/vda3")
            # Корень btrfs поднялся, подтома реально есть и смонтированы, а
            # не просто «какая-то файловая система btrfs существует»: голая
            # `btrfs subvolume list /` завершается с кодом 0 даже без
            # единого подтома, поэтому регресс в раскладке она бы не
            # поймала (финальное ревью, M1).
            # Имена подтомов в выводе `btrfs subvolume list` без
            # начального слэша, хотя disko-luks-btrfs.nix объявляет их как
            # "/root"/"/home"/"/nix" (подтверждено чтением
            # lib/types/btrfs.nix в disko: subvol.name подставляется как
            # есть в "$MNTPOINT/''${subvol.name}", а начальный "/"
            # сливается с собственным разделителем точки монтирования,
            # поэтому подтом на деле создаётся как "root" относительно
            # корня ФС).
            machine.succeed("btrfs subvolume list / | grep -q ' path root$'")
            machine.succeed("findmnt /home")
            machine.succeed("findmnt /nix")
            # swap реально активен на расшифрованном mapper-устройстве, а не
            # на сыром разделе (доказывает, что вложенность LUKS -> swap
            # действительно работает — единственное, что дизайн-документ
            # отметил как не проверенное примером). Юнит swap ждём явно:
            # extraTestScript запускается сразу после собственного
            # `wait_for_unit("local-fs.target")` disko, но у swap.target нет
            # порядка относительно local-fs.target, и без этого проверка
            # swapon ниже верна лишь *обычно*, а не гарантированно
            # (финальное ревью, M3) — на практике она и так выигрывает,
            # потому что mapper появляется ещё в initrd, но самое
            # важное утверждение этой ветки не должно быть гоночным.
            machine.wait_for_unit("dev-mapper-cryptswap.swap")
            # ВАЖНО: `swapon --show` показывает *каноническое* устройство
            # (/dev/dm-N), а не симлинк /dev/mapper/*, поэтому grep по
            # /dev/mapper/cryptswap не совпадает НИКОГДА, даже когда swap
            # активен корректно — подтверждено ручным запуском `swapon
            # --show` без grep (показал /dev/dm-0, [SWAP] в lsblk и
            # активный юнит dev-mapper-cryptswap.swap) и чтением
            # собственного сгенерированного disko скрипта активации,
            # который сначала разворачивает симлинк:
            # `grep -q "^$(readlink -f /dev/mapper/cryptswap) "`. Здесь
            # повторяем именно этот шаблон вместо буквального сравнения строк.
            machine.succeed(
                "swapon --show | grep -q \"^$(readlink -f /dev/mapper/cryptswap) \""
            )
            # boot.resumeDevice указывает куда надо — проверяем параметры
            # ядра активированной системы, а не просто существование опции на
            # этапе eval. Утверждаем точное значение (а не просто что
            # "resume=" где-то встречается), чтобы будущий откат на сырой
            # раздел (например /dev/vda3 вместо mapper-устройства)
            # действительно провалил эту проверку (финальное ревью, M2).
            machine.succeed(
                'grep -q "resume=/dev/mapper/cryptswap" /proc/cmdline'
            )
          '';
        };

        # Дёшево (секунды, без VM): shellcheck каждого скрипта в bin/ и тесты
        # bin/ai и bin/claude-sync с подставными заглушками (tests/ai-test.sh;
        # jq нужен claude-sync). Подходит после
        # каждой правки: `nix build .#checks.x86_64-linux.scripts` или
        # `make test`.
        # (Раньше называлась agent-sandbox-cli; песочница и её тесты
        # переехали в ветку `agent-sandbox` 2026-11-02.)
        scripts =
          pkgs.runCommand "scripts-check"
            {
              nativeBuildInputs = with pkgs; [ bash coreutils gnugrep shellcheck jq ];
            }
            ''
              cp -r ${./bin} bin
              cp -r ${./tests} tests
              chmod -R u+w .
              shellcheck -x bin/* tests/*.sh
              bash tests/ai-test.sh
              touch $out
            '';

        # Подтверждает, что Secure Boot работает именно с выбором этого
        # репозитория boot.initrd.systemd.enable = true, через собственную
        # апстримную тестовую архитектуру lanzaboote (вендорную, см.
        # modules/nixos/secure-boot-test/systemd-initrd.nix — в
        # заголовочном комментарии этого файла полное описание
        # происхождения и «почему»). НЕ проверяет disko-luks-btrfs.nix и
        # secure-boot.nix — см. docs/superpowers/specs/2026-08-10-secure-boot-design.md,
        # раздел "Two Checks, Not One Combined Test". Композицию этих двух
        # модулей покрывает вычисление .#mimir (`nix flake check --no-build`).
        secure-boot-signing = pkgs.testers.runNixOSTest {
          imports = [ ./modules/nixos/secure-boot-test/systemd-initrd.nix ];
          globalTimeout = 5 * 60;
          extraBaseModules = {
            imports = [ lanzaboote.nixosModules.lanzaboote ];
          };
        };
      };
    };
}
