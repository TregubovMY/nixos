# Интерактивный podman для разовых проектных контейнеров (system-plan.md §5.3)
# -- не то же самое, что декларативное использование
# virtualisation.oci-containers в dev-databases.nix, хотя обоим нужен один и
# тот же virtualisation.podman.enable (безопасно ставить true в обоих;
# модульная система NixOS ругается только на *конфликтующие* значения
# обычной bool-опции, а не на одинаковые, заданные несколькими модулями).
{ config, lib, pkgs, ... }:
{
  virtualisation.podman.enable = true;

  # docker/docker-compose для проектных репозиториев, поставляющих
  # docker-compose.yml и ожидающих настоящий Docker CLI/сокет -- просили
  # вживую 2026-10-19. Это не второй контейнерный движок (dockerd): podman
  # уже реализует Docker Engine API, так что здесь он просто выставлен так,
  # как ждёт Docker-инструментарий, вместо двух демонов/хранилищ образов,
  # работающих бок о бок над одной и той же задачей.
  #   dockerCompat: делает саму команду `docker` алиасом `podman`.
  virtualisation.podman.dockerCompat = true;

  # Сокет Docker API -- ПОЛЬЗОВАТЕЛЬСКИЙ (rootless), а не системный
  # /run/docker.sock (ревью 2026-11-13). Раньше здесь были
  # `dockerSocket.enable = true` и группа `podman`: это давало любому процессу
  # пользователя root на хосте БЕЗ пароля (rootful-контейнер с `-v /:/host`
  # через сокет) -- в отличие от sudo, который пароль спрашивает. В том числе
  # агенту на хосте, которому sudo запрещён, а python/node разрешены.
  # Теперь docker-compose/SDK/testcontainers ходят в rootless-сокет
  # $XDG_RUNTIME_DIR/podman/podman.sock через DOCKER_HOST: контейнеры работают
  # от имени пользователя, root на хосте через них не получить.
  # Цена: образы и тома, созданные раньше через системный сокет (rootful,
  # /var/lib/containers), из rootless не видны -- их нужно один раз
  # пересоздать/перетянуть (`sudo podman volume ls` покажет старые).
  # Контейнеры dev-databases.nix это не затрагивает: их запускает systemd от
  # root, без сокета.
  systemd.user.sockets.podman.wantedBy = [ "sockets.target" ];
  # extraInit, а не sessionVariables: путь зависит от XDG_RUNTIME_DIR, которого
  # на этапе pam_env ещё может не быть. Уже заданный DOCKER_HOST не трогаем.
  environment.extraInit = ''
    if [ -z "''${DOCKER_HOST:-}" ] && [ -n "''${XDG_RUNTIME_DIR:-}" ]; then
      export DOCKER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"
    fi
  '';

  # docker-compose v2 (бинарь на Go, говорит с настоящим Docker Engine API) --
  # НЕ podman-compose (отдельная переимплементация на Python со своими
  # пробелами в совместимости); направить настоящий docker-compose на
  # rootless-сокет podman (DOCKER_HOST выше) — самое близкое соответствие его
  # поведению против настоящего Docker, для существующих docker-compose.yml,
  # писавшихся и тестировавшихся против настоящего Docker.
  environment.systemPackages = [ pkgs.docker-compose ];

  # Podman поставляется БЕЗ настроенных реестров для неполных имён (в отличие
  # от Docker Hub, неявного в настоящем Docker) -- подтверждено вживую на
  # собственных контейнерах postgres/redis из dev-databases.nix, которым
  # пришлось использовать полные ссылки `docker.io/library/postgres:16`,
  # чтобы избежать "short-name ... did not resolve to an alias" при старте
  # контейнера. docker-compose.yml существующих проектов почти всегда
  # используют короткие имена (`postgres:16`, `redis:7`, ...), и переписывать
  # их не нам -- поэтому, в отличие от собственных контейнеров
  # dev-databases.nix, чинится это в конфиге реестров, а не в ссылках на
  # образы. `registries.settings` — актуальная (не устаревшая) опция Nix; она
  # 1:1 соответствует TOML-таблице `[registries.search]` в
  # containers-registries.conf.
  virtualisation.containers.registries.settings.search.registries = [ "docker.io" ];

  # Rootless podman (pasta) по умолчанию не достаёт из контейнера до
  # loopback хоста: `host.docker.internal:host-gateway` разрешается в
  # 169.254.1.2, и подключение к нему даёт "connection refused" для
  # сервисов, привязанных к 127.0.0.1 -- например postgres из
  # dev-databases.nix (опубликован на 127.0.0.1:5432). Compose-файлы
  # проектов (crypton и broker из eshk) обращаются к хостовой БД именно так.
  # Проверено вживую 2026-10-19: `--network=pasta:--map-host-loopback,169.254.1.2`
  # делает так, что 169.254.1.2:5432 попадает в 127.0.0.1:5432 хоста. Задано
  # как опция pasta по умолчанию, чтобы проектам не нужны были сетевые флаги
  # на каждый контейнер. Читает её только rootless-бэкенд pasta; rootful
  # netavark игнорирует.
  virtualisation.containers.containersConf.settings.network.pasta_options = [
    "--map-host-loopback"
    "169.254.1.2"
  ];
}
