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
  #   dockerSocket: делает симлинк /run/docker.sock на собственный сокет
  #     podman (nixpkgs nixos/modules/virtualisation/podman/default.nix) --
  #     именно по этому пути Docker-инструменты (docker-compose, SDK,
  #     testcontainers) ищут сокет по умолчанию, переопределять DOCKER_HOST
  #     в .env/CI-конфиге проекта не нужно. Жёстким assert'ом конфликтует с
  #     virtualisation.docker.enable (владеть этим сокетом может только один) --
  #     ещё одна причина не включать вдобавок настоящий Docker.
  virtualisation.podman.dockerCompat = true;
  virtualisation.podman.dockerSocket.enable = true;

  # "Users must be in the podman group in order to connect" (документация
  # опции dockerSocket) -- без этого docker-compose из проекта получил бы
  # permission denied при обращении к /run/docker.sock, хотя сокет есть.
  # Та же оговорка про эквивалент root, что и в документации самой опции:
  # члены группы достигают принадлежащего root хранилища/образов podman, что
  # совпадает с тем, что членство в `wheel` (sudo) уже даёт `max` на этой машине.
  users.users.max.extraGroups = [ "podman" ];

  # docker-compose v2 (бинарь на Go, говорит с настоящим Docker Engine API) --
  # НЕ podman-compose (отдельная переимплементация на Python со своими
  # пробелами в совместимости); направить настоящий docker-compose на
  # /run/docker.sock из dockerSocket — самое близкое соответствие его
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
