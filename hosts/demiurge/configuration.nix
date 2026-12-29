# Машина "demiurge". Всё общее лежит в ../common.nix; этот файл только даёт
# имя машине. Её отчёт о железе, ./facter.json, пишет bin/install-host на самой
# машине, и он коммитится.
{ config, ... }:
{
  imports = [ ../common.nix ../../modules/nixos/work-secrets.nix ];
  networking.hostName = "demiurge";

  # Публичный ключ для входящего SSH на demiurge (запрошено 2026-12-29;
  # приватный ключ остаётся на клиентском устройстве). NixOS кладёт ключи из
  # этой опции в /etc/ssh/authorized_keys.d/<user> рядом с ~/.ssh/authorized_keys.
  users.users.${config.mainUser}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHQHmm7uo49oTUWVMKCD6aXLD0AtKSNWWdXqYGK9US2"
  ];

  # Throne (прокси) на этом конкретном хосте уже настроен и работает -- см.
  # собственный комментарий в hosts/common.nix о том, почему это не может быть
  # общим значением по умолчанию (ломает первую сборку свежей установки на
  # любом ДРУГОМ хосте, до того как там появится ЕГО Throne).
  desktopApps.rubymine.enable = true;
  desktopApps.orca.enable = true;

  # Эта машина без локальных настроек неработоспособна (папки VM, корпоративные
  # CA, идентичность git): сборка с заготовкой local.example -- ошибка, а не
  # предупреждение (hosts/common.nix, localConfig.required). Собирать через
  # `make switch HOST=demiurge`.
  localConfig.required = true;

  # Какие папки видит VM агентов (agentVm.mounts) и где kandev держит
  # worktree'ы -- в локальных настройках (local.example/default.nix): это пути
  # конкретного человека, а не свойство машины.
}
