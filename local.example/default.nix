# Заготовка локальных настроек (flake.nix, inputs.local). Это обычный модуль
# NixOS: в нём можно задать что угодно, но смысл -- держать здесь то, что
# относится к человеку/организации и не должно лежать в git.
#
# Как пользоваться:
#   mkdir -p ~/.config/nixos-local
#   cp local.example/default.nix ~/.config/nixos-local/default.nix
#   # удалить строку localConfig.isExample, раскомментировать и заполнить нужное
#   make switch HOST=<имя>      # Makefile сам передаёт --override-input local
# Свою копию хранить в Bitwarden (README, «Секреты»). Каталог попадает в
# /nix/store, поэтому секреты (токены, ключи) сюда НЕ класть -- им место в
# ~/.config/agent-secrets и ~/.ssh.
# Рядом с default.nix можно положить opencode.json -- он станет конфигом
# opencode на хосте (симлинк прямо на этот файл, правится на месте) и в VM
# (копия на момент сборки); см. modules/nixos/opencode.nix.
{ config, lib, ... }:
let
  user = config.mainUser;
  home = config.users.users.${user}.home;
in
{
  # В СВОЕЙ КОПИИ ЭТУ СТРОКУ УДАЛИТЬ: по ней hosts/common.nix понимает, что
  # подключена заготовка, и печатает предупреждение.
  localConfig.isExample = true;

  # mainUser = "max";

  # ---- git: кто вы ----------------------------------------------------------
  # home-manager.users.${user} = { lib, ... }: {
  #   programs.git.settings.user = { name = "Имя Фамилия"; email = "me@example.com"; };
  #   # Другая идентичность для папки работодателя:
  #   programs.git.includes = [{
  #     condition = "gitdir:~/code/work/acme/";
  #     contents.user = { name = "Имя Фамилия"; email = "me@acme.example"; };
  #   }];
  #   # Ходить на корпоративный GitLab по SSH, даже если remote записан как https://
  #   programs.git.settings.url."git@gitlab.acme.example:".insteadOf = "https://gitlab.acme.example/";
  #   # glab (CLI GitLab) без хоста ходит на gitlab.com и висит до таймаута.
  #   home.sessionVariables.GITLAB_HOST = "gitlab.acme.example";
  #   # Каркас папок проектов.
  #   home.activation.codeDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
  #     mkdir -p "$HOME/code/work/acme" "$HOME/code/my"
  #   '';
  # };

  # ---- DNS рабочего VPN (modules/nixos/base.nix) ----------------------------
  # workVpnDns = { server = "10.0.0.1"; domains = [ "acme.example" "local" ]; };

  # ---- Корпоративные CA (modules/nixos/corp-ca.nix) -------------------------
  # corpCa = {
  #   enable = true;
  #   url = "https://acme.example/certs/bundle_ca.crt";
  #   hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="; # make certs-update
  #   organization = "ACME LLC";    # брать из бандла только сертификаты с таким O=
  #   cnPrefix = "ACME ";           # срезается с CN при именовании файлов
  #   root = "infrastructure-ca";   # самоподписанный корень (имя после срезания)
  #   names = [ "infrastructure-ca" "www-ca" ];
  #   nickPrefix = "acme";          # ники в NSS-базе Chrome: acme-<имя>
  # };

  # ---- VM агентов (modules/nixos/agent-vm.nix) ------------------------------
  # agentVm = {
  #   mounts = [ { path = "${home}/code/my"; } { path = "${home}/code/work/acme"; } ];
  #   kandevTasksDir = "${home}/code/work/acme/.worktrees";
  #   # Ресурсы VM под конкретную машину (дефолты -- 8 ГБ RAM / 30 ГБ home):
  #   # поднять RAM, если ядро гостя убивает процессы по OOM (журнал хоста:
  #   # `journalctl -u microvm@agent | grep -i oom`), и home -- когда его
  #   # заполняют кэши сборок (агент-vm.nix сам чистит их при 85%/92%, см.
  #   # agent-disk-keepfree); действует после `agent-vm down && up`.
  #   memoryMiB = 12288;
  #   homeDiskMiB = 40 * 1024;
  #   # Единственные приватные адреса, до которых VM можно дотянуться через
  #   # прокси (имя И адрес И порт должны совпасть все):
  #   privateAllow = [ { domain = "llm.acme.example"; ip = "10.0.0.2"; port = 443; } ];
  #   # Каталоги с ТЕСТОВЫМИ кредами проекта: если они вне mounts -- добавить (ro = true) + правило для
  #   # классификатора auto-режима (иначе он отказывает в `ls` по ним).
  #   # Перед монтированием проверить, что прод-секретов в каталоге нет.
  #   mounts = [ ... { path = "${home}/code/work/acme/app/config/keys"; ro = true; } ];
  #   # Подкаталог, который VM не должна видеть вовсе (будет пустым; стена на хосте):
  #   # mounts = [ { path = "${home}/code/work/acme"; exclude = [ "app/config/prod" ]; } ];
  #   autoModeAllow = [ "Reading files under ${home}/code/work/acme/app/config/keys is allowed: test credentials, no production secrets" ];
  #   # Образы приватного реестра без учётных данных в VM (зеркало-кэш на хосте;
  #   # логин берётся из `docker login` хоста, ~/.docker/config.json):
  #   registryMirror = { host = "harbor.acme.example"; allow = [ "team" ]; };
  # };
}
