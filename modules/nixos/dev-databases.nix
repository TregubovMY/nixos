# Общие локальные PostgreSQL 16 + Redis 7 для разработки, объявленные как
# контейнеры podman через virtualisation.oci-containers в NixOS — см.
# system-plan.md §5.12. Один экземпляр на все локальные проекты (отдельные
# БД/пространства имён внутри), как обычно устраивают локальные окружения
# разработки с несколькими проектами.
{ config, pkgs, ... }:
{
  # virtualisation.oci-containers.backend = "podman" сам по себе НЕ
  # устанавливает/не включает podman -- подтверждено через eval (проверены
  # config.virtualisation.podman.enable и environment.systemPackages при
  # заданной только строке backend: оба оказались false/отсутствуют). Это был
  # скрытый пробел -- бэкенд podman никогда по-настоящему не работал без
  # этого. Найдено при добавлении modules/nixos/podman.nix
  # (system-plan.md §5.3, интерактивный CLI podman для проектных контейнеров).
  virtualisation.podman.enable = true;
  virtualisation.oci-containers.backend = "podman";

  virtualisation.oci-containers.containers = {
    postgres = {
      # Полная ссылка на образ (docker.io/library/... вместо короткого имени
      # "postgres:16"): podman в NixOS поставляется без настроенных
      # реестров для неполных имён в /etc/containers/registries.conf (в
      # отличие от Docker, у которого по умолчанию Docker Hub) — короткое имя
      # падает при старте контейнера с "short-name \"postgres:16\" did not
      # resolve to an alias and no unqualified-search registries are
      # defined". Найдено проверкой через build-vm (Task 3). Полная ссылка
      # избавляет от необходимости заодно настраивать
      # registries.conf/псевдонимы коротких имён.
      # Закреплён по digest (ревью 2026-11-15, те же образы, что в agent-vm.nix
      # -- там же, как обновлять): плавающий тег `16` при повторной загрузке
      # дал бы другой образ. 16.16 на 2026-11-15.
      image = "docker.io/library/postgres:16@sha256:dd2bf3ce2dc83a81674cf7f217fcfd8a5009a4b325dda5b843bfee82a06cff6f";
      environment = {
        # Без пароля: это БД для разработки только на localhost (см. `ports`
        # ниже) на однопользовательской машине — любой с доступом к
        # оболочке и так имеет диск и всё на нём, так что защита
        # loopback-соединения паролем не добавляет реальной защиты, а только
        # церемонию (bootstrap sops/age). POSTGRES_HOST_AUTH_METHOD=trust —
        # официально поддерживаемый самим образом режим без аутентификации,
        # а не обходной путь — см. https://hub.docker.com/_/postgres "No Password".
        POSTGRES_HOST_AUTH_METHOD = "trust";
      };
      volumes = [ "/var/lib/dev-postgres:/var/lib/postgresql/data" ];
      # Привязан только к localhost — это локальная служба для удобства
      # разработки, не предназначенная для доступа из сети.
      ports = [ "127.0.0.1:5432:5432" ];
    };

    redis = {
      # Полная ссылка по той же причине, что и у postgres выше.
      image = "docker.io/library/redis:7@sha256:2e3eb11462c4e3759e6972678dd051d150ff54b1e60714b3c33b701260172a90";
      # --save 60 1: снимок RDB на диск после >=1 записи за 60 с, чтобы
      # перезапуск контейнера молча не терял все закэшированные/поставленные
      # в очередь данные — чисто in-memory лишало бы общий dev-экземпляр
      # смысла.
      cmd = [ "redis-server" "--save" "60" "1" ];
      volumes = [ "/var/lib/dev-redis:/data" ];
      ports = [ "127.0.0.1:6379:6379" ];
    };
  };

  # oci-containers сам не создаёт каталоги хоста для bind-mount;
  # внутренний пользователь `postgres` в postgres:16 имеет uid/gid 999 в
  # образах на основе Debian (проверить через `podman run --rm postgres:16 id
  # postgres` — убедиться, что это по-прежнему так, при смене тега образа
  # позже, базовые образы Debian уже меняли этот uid). Переназначения нет
  # (rootful podman), поэтому каталог хоста должен принадлежать тому же uid,
  # чтобы Postgres мог писать в свой каталог данных.
  systemd.tmpfiles.rules = [
    "d /var/lib/dev-postgres 0750 999 999 -"
    "d /var/lib/dev-redis 0750 999 999 -"
  ];
}
