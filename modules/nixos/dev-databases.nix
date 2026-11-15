# Общие локальные PostgreSQL 16 + Redis 7 для разработки: один экземпляр на все
# локальные проекты (отдельные БД/пространства имён внутри), на
# 127.0.0.1:5432 и :6379 -- см. system-plan.md §5.12.
#
# Это ОБЫЧНЫЕ контейнеры пользователя (rootless podman), а не системные службы
# (2026-11-15, просьба: «зачем мне базы в виде системных сервисов, почему не
# просто контейнеры»). До этого их объявлял virtualisation.oci-containers:
# системные юниты podman-postgres/podman-redis запускали их от ROOT, в
# системном хранилище podman. Минусы той схемы:
# - rootful-контейнеры, тогда как всё остальное на хосте с 2026-11-13 rootless
#   (podman.nix); Postgres без пароля при этом доступен любому процессу машины
#   (`COPY ... PROGRAM` = команда в контейнере, работающем от root хоста);
# - в `docker ps` пользователя их не было видно, только `sudo podman ps`;
# - остановить/посмотреть логи -- через systemctl/journalctl, а не docker.
# Теперь: контейнеры `dev-postgres` и `dev-redis` в хранилище пользователя,
# видны в `docker ps`, управляются `docker stop/start/logs`, данные -- в
# именованных томах `dev-postgres`/`dev-redis` (`docker volume ls`).
#
# Декларативной остаётся одна вещь -- пользовательский юнит `dev-databases`
# (ниже): при входе в сессию он создаёт контейнеры, если их нет, и запускает,
# если остановлены. Больше он ничем не управляет: остановленный руками
# контейнер остаётся остановленным до следующего входа или `systemctl --user
# restart dev-databases`.
# Почему не quadlet (`.container`-юниты podman): он делает из каждого
# контейнера службу systemd со своим перезапуском -- то самое «системные
# сервисы», от которого уходили; `docker stop` там спорил бы с systemd.
# Почему не `--restart=always` + podman-restart.service: тот только запускает
# существующие контейнеры, а создать их на свежей машине всё равно нужен свой
# шаг -- проще один юнит на оба дела.
#
# Данные прежней схемы (/var/lib/dev-postgres, /var/lib/dev-redis, владелец
# uid 999) сами не переносятся: `pg_dumpall` до switch, `psql -f` после
# (docs/REFERENCE.md, «Postgres/Redis для локальной разработки»). Старые
# каталоги остаются на диске, пока их не удалить руками.
{ config, lib, pkgs, ... }:
let
  # Метка на контейнере: хэш его описания. Меняется описание (образ, порт,
  # команда) -- юнит пересоздаёт контейнер; том с данными при этом остаётся.
  label = "dev-databases.spec";

  containers = {
    dev-postgres = {
      # Полная ссылка (docker.io/library/...), а не короткое имя: надёжнее, чем
      # зависеть от настройки поиска по реестрам (podman.nix). Закреплён по
      # digest (ревью 2026-11-15, те же образы, что в agent-vm.nix -- там же,
      # как обновлять): плавающий тег `16` при повторной загрузке дал бы другой
      # образ. 16.16 на 2026-11-15.
      image = "docker.io/library/postgres:16@sha256:dd2bf3ce2dc83a81674cf7f217fcfd8a5009a4b325dda5b843bfee82a06cff6f";
      args = [
        # Без пароля: БД для разработки только на localhost (см. -p ниже) на
        # однопользовательской машине. POSTGRES_HOST_AUTH_METHOD=trust --
        # официально поддерживаемый образом режим, см.
        # https://hub.docker.com/_/postgres "No Password".
        "-e" "POSTGRES_HOST_AUTH_METHOD=trust"
        "-v" "dev-postgres:/var/lib/postgresql/data"
        # Только localhost: локальная служба, не для доступа из сети.
        "-p" "127.0.0.1:5432:5432"
      ];
      cmd = [ ];
    };
    dev-redis = {
      image = "docker.io/library/redis:7@sha256:2e3eb11462c4e3759e6972678dd051d150ff54b1e60714b3c33b701260172a90";
      args = [ "-v" "dev-redis:/data" "-p" "127.0.0.1:6379:6379" ];
      # --save 60 1: снимок RDB на диск после >=1 записи за 60 с, чтобы
      # перезапуск контейнера не терял закэшированные/поставленные в очередь
      # данные.
      cmd = [ "redis-server" "--save" "60" "1" ];
    };
  };

  ensure = name: c: ''
    ensure ${lib.escapeShellArg name} ${builtins.hashString "sha256" (builtins.toJSON c)} \
      ${lib.escapeShellArgs (c.args ++ [ c.image ] ++ c.cmd)}
  '';

  start = pkgs.writeShellScript "dev-databases-start" ''
    set -eu
    # ensure <имя> <хэш описания> <аргументы podman run...>
    ensure() {
      name=$1 spec=$2; shift 2
      if podman container exists "$name"; then
        have=$(podman container inspect --format '{{ index .Config.Labels "${label}" }}' "$name" 2>/dev/null || true)
        if [ "$have" = "$spec" ]; then
          podman start "$name" >/dev/null
          return 0
        fi
        # Контейнер с этим именем, но без нашей метки, -- чей-то свой: не трогаем.
        if [ -z "$have" ] || [ "$have" = "<no value>" ]; then
          echo "dev-databases: container $name exists but was not created by this unit -- remove or rename it" >&2
          return 1
        fi
        # Описание изменилось (образ и т.п.): пересоздать, том с данными остаётся.
        podman rm -f "$name" >/dev/null
      fi
      podman run -d --name "$name" --label "${label}=$spec" "$@" >/dev/null
    }
    ${lib.concatStrings (lib.mapAttrsToList ensure containers)}
  '';
in
{
  virtualisation.podman.enable = true;

  systemd.user.services.dev-databases = {
    description = "Dev Postgres + Redis as the user's own (rootless) containers";
    wantedBy = [ "default.target" ];
    # Только основной пользователь: default.target есть и у служебных
    # пользователей с сессией (dms-greeter на экране входа) -- им базы не нужны,
    # а порты заняли бы.
    unitConfig.ConditionUser = config.mainUser;
    # /run/wrappers: rootless podman нужны setuid-обёртки newuidmap/newgidmap.
    path = [ config.virtualisation.podman.package "/run/wrappers" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = start;
      # Аккуратная остановка при выходе из сессии/выключении: Postgres получает
      # SIGTERM и время завершить контрольную точку, а не гибнет вместе с
      # cgroup сессии.
      ExecStop = "${config.virtualisation.podman.package}/bin/podman stop -i -t 30 ${lib.concatStringsSep " " (lib.attrNames containers)}";
      # Первая загрузка образа требует сети (прокси может быть ещё не поднят).
      Restart = "on-failure";
      RestartSec = 30;
    };
  };
}
