# Вендорено из nix/tests/lanzaboote/common/image.nix в lanzaboote (закреплённая
# ревизия 7c9a54a7f87b4539ddbd8bda09a8a5f5f9361aa9, совпадает с flake.lock этого
# репозитория — полное описание происхождения см. в ../systemd-initrd.nix).
#
# Та же поправка глубины пути на один уровень, что и в ./lanzaboote.nix: все
# ссылки `../../fixtures/uefi-keys` ниже здесь имеют вид `../fixtures/uefi-keys`.
# Содержимое в остальном не изменено. Комментарии без русского текста ниже --
# апстримные, оставлены на английском как есть, чтобы вендорная копия
# сверялась с апстримом без шума в диффе.
#
# Это собственный механизм сборки образа на systemd-repart у апстрима —
# совершенно другой механизм, чем настоящая раскладка диска этого репозитория
# (disko-luks-btrfs.nix использует disko, чтобы разметить пустой виртуальный
# диск во время загрузки VM; здесь заранее собирается готовый образ с
# отдельными разделами ESP/nix-store/root, а переменные аутентификации UEFI
# записываются прямо на ESP для автоматической регистрации через `sbctl
# enroll-keys`). См. заголовочный комментарий ../systemd-initrd.nix и
# docs/superpowers/specs/2026-08-10-secure-boot-design.md ("Two Checks, Not One
# Combined Test") о том, почему эти две проверки намеренно не объединены.
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
let
  espLabel = "esp";
  nixStorePartitionLabel = "nix-store";
  rootPartitionLabel = "root";

  cfg = config.boot.lanzaboote;

  authVariables =
    let
      format = pkgs.formats.yaml { };
      sbctlConfig = format.generate "sbctl.conf" {
        keydir = "${../fixtures/uefi-keys/keys}";
        guid = "${../fixtures/uefi-keys/GUID}";
      };
    in
    pkgs.runCommand "auth-variables" { nativeBuildInputs = [ pkgs.sbctl ]; } ''
      mkdir -p $out
      cd $out
      sbctl enroll-keys \
        --yes-this-might-brick-my-machine \
        --config ${sbctlConfig} --export auth
    '';

  espFiles = pkgs.runCommand "esp-files" { } (
    ''
      mkdir -p $out
      ln -s ${config.system.build.toplevel} system-1-link
      ${cfg.installCommand} \
    ''
    + (
      if config.lanzabooteTest.keyFixture then
        # Use the key fixtures directly because we cannot set them via the module
        # as the options cannot point to store paths.
        ''
          --public-key ${../fixtures/uefi-keys}/keys/db/db.pem \
          --private-key ${../fixtures/uefi-keys}/keys/db/db.key \
        ''
      else
        ''
          --public-key ${cfg.publicKeyFile} \
          --private-key ${cfg.privateKeyFile} \
        ''
    )
    + ''
      $out \
      system-1-link
    ''
  );

  closureInfo = pkgs.closureInfo {
    rootPaths = [ config.system.build.toplevel ];
  };

  # Build the nix state at /nix/var/nix for the image
  #
  # This does two things:
  # (1) Setup the initial profile
  # (2) Create an initial Nix DB so that the nix tools work
  nixState = pkgs.runCommand "nix-state" { nativeBuildInputs = [ pkgs.buildPackages.nix ]; } ''
    mkdir -p $out/profiles
    ln -s ${config.system.build.toplevel} $out/profiles/system-1-link
    ln -s /nix/var/nix/profiles/system-1-link $out/profiles/system

    export NIX_STATE_DIR=$out
    nix-store --load-db < ${closureInfo}/registration
  '';
in
{
  imports = [ "${modulesPath}/image/repart.nix" ];

  fileSystems = {
    "/boot" = {
      device = "/dev/disk/by-partlabel/${espLabel}";
      fsType = "vfat";
      options = [ "umask=077" ];
    };
    "/" =
      if config.lanzabooteTest.persistentRoot then
        {
          device = "/dev/disk/by-partlabel/${rootPartitionLabel}";
          fsType = "ext4";
        }
      else
        {
          fsType = "tmpfs";
          options = [ "mode=755" ];
        };
    "/nix/store" = {
      device = "/dev/disk/by-partlabel/${nixStorePartitionLabel}";
      fsType = "erofs";
      options = [ "ro" ];
    };
  };

  system.image = {
    id = config.system.name;
    version = config.system.nixos.version;
  };

  system.build.espFiles = espFiles;

  image.repart = {
    # Одно намеренное отличие от вендорного апстрима (см. заголовочный
    # комментарий в начале этого файла): nixpkgs добавил `image.repart.enable`
    # (`mkEnableOption`, по умолчанию false) между нашими пинами nixpkgs от
    # 2026-08-07 и 2026-10-15, в рамках поддержки нескольких образов
    # (nixos/modules/image/images.nix). До этого изменения этот блок `config`
    # применялся безусловно; теперь весь блок -- включая
    # `system.build.image = cfg.image;`, который ../common/image-helper.nix
    # читает через `machine.system.build.image` -- находится за
    # `lib.mkIf cfg.enable`. Апстримный lanzaboote v1.1.0 (наш пин) старше
    # этого изменения и никогда его не задаёт. Без этой строки тест падает при
    # eval с "attribute 'image' missing" на `machine.system.build.image`.
    enable = true;
    name = config.system.name;
    mkfsOptions = {
      # Makes the build significantly faster by slimming down the images.
      erofs = [ "-z lz4" ];
    };
    partitions = {
      "esp" = {
        contents = {
          "/".source = espFiles;
        }
        // lib.optionalAttrs config.lanzabooteTest.keyFixture {
          "/loader/keys/auto/PK.auth".source = "${authVariables}/PK.auth";
          "/loader/keys/auto/KEK.auth".source = "${authVariables}/KEK.auth";
          "/loader/keys/auto/db.auth".source = "${authVariables}/db.auth";
        };
        repartConfig = {
          Type = "esp";
          Format = config.fileSystems."/boot".fsType;
          Label = espLabel;
          SizeMinBytes = if config.nixpkgs.hostPlatform.isx86_64 then "64M" else "128M";
          UUID = "a3c9c5a1-1a9a-451c-bdac-a80bacb4170b";
        };
      };
      "nix-store" = {
        storePaths = [ config.system.build.toplevel ];
        nixStorePrefix = "/";
        repartConfig = {
          Type = "linux-generic";
          Format = config.fileSystems."/nix/store".fsType;
          Label = nixStorePartitionLabel;
          Minimize = "best";
        };
      };
    }
    // lib.optionalAttrs config.lanzabooteTest.persistentRoot {
      "root" = {
        contents = {
          "/nix/var/nix".source = nixState;
        };
        repartConfig = {
          Type = "root";
          Format = config.fileSystems."/".fsType;
          Label = rootPartitionLabel;
          SizeMinBytes = "1M";
        };
      };
    };
  };

  virtualisation = {
    directBoot.enable = false;
    mountHostNixStore = false;
    fileSystems = lib.mkForce { };
    useDefaultFilesystems = false;

    useEFIBoot = true;

    # `useSecureBoot` убран между нашими пинами nixpkgs от 2026-08-07 и
    # 2026-10-15 ("no longer has any effect; please remove it. The default OVMF
    # now always supports Secure Boot.") -- тот же разрыв между вендорной
    # копией и пином апстрима, что у `image.repart.enable` выше. OVMFFull.fd
    # ниже и так уже является прошивкой с поддержкой Secure Boot, которую
    # раньше выбирала эта опция.
    efi.OVMF = pkgs.OVMFFull.fd;
  };
}
