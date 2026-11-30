# agent-vm: microVM (своё ядро, свой Docker) для AI-агентов, которым нужны
# контейнеры, за сетью, ведущей ТОЛЬКО в интернет.
#
# Дизайн, модель угроз и отвергнутые альтернативы:
#   docs/superpowers/specs/2026-10-30-agent-vm-design.md
# Повседневное использование: `agent-vm` (bin/agent-vm), docs/AGENT-VM.md.
#
# Общая схема:
#
#   хост                                       гость (microvm.nix, qemu+KVM)
#   ----                                       -----------------------------
#   agentbr 10.200.0.1/24 ----- vm-agent ----- eth 10.200.0.2/24, БЕЗ шлюза
#   agent-vm-proxy (sing-box) 10.200.0.1:3128 <-- HTTP(S)_PROXY, прокси docker
#        | отбрасывает приватные/особые IP (см. ниже)
#        v
#   смешанный inbound Throne 127.0.0.1:2080  -> собственные правила маршрутизации пользователя
#
# Почему ПРОКСИ, а не NAT: Throne пользователя часть трафика пускает напрямую,
# а часть через прокси по собственным правилам, а на некоторых хостах
# добавляется домашний OpenVPN (tun0). При NAT пакеты гостя шли бы по таблице
# маршрутов хоста, то есть и в LAN, и в VPN. Здесь у гостя вообще нет маршрута
# за пределы канала, а хост отбрасывает всё с agentbr, кроме одного TCP-порта,
# так что достижим только фильтрующий прокси.
#
# Почему фильтр -- это второй sing-box, а не Squid/tinyproxy (найдено вживую,
# 2026-10-30, проверено на поддельном SOCKS-сервере): после действия маршрута
# `resolve` sing-box отдаёт SOCKS-upstream уже проверенный IPv4-АДРЕС, а не имя
# хоста. Поэтому адрес, проверенный на частные диапазоны, -- именно тот, к
# которому подключается Throne, и DNS rebinding (имя, которое при проверке
# разрешается в публичный IP, а при подключении -- в приватный адрес VPN) работать не
# может. Squid/tinyproxy передают ИМЯ дальше, и Throne разрешал бы его второй
# раз. Побочный эффект: Throne видит литералы IP, поэтому его правила DOMAIN
# срабатывают, только когда Throne сниффит TLS SNI / HTTP Host на своём inbound
# -- приёмочный тест в спецификации ("домен, достижимый только через прокси
# Throne").
{ config, lib, pkgs, ... }:
let
  cfg = config.agentVm;

  hostIp = "10.200.0.1";
  guestIp = "10.200.0.2";
  subnet = "10.200.0.0/24";
  proxyPort = 3128;
  proxyUrl = "http://${hostIp}:${toString proxyPort}";
  noProxy = "localhost,127.0.0.1,${subnet}";
  bridge = "agentbr"; # <= 15 символов (IFNAMSIZ)
  tap = "vm-agent"; # соглашение microvm.nix: имена tap начинаются с vm-
  stateDir = "/var/lib/agent-vm";

  # Всё, что никогда не должно быть достижимо через прокси. `ip_is_private`
  # покрывает RFC1918, loopback, link-local и ULA; явный список добавляет то,
  # чего он не покрывает: "эту сеть", CGNAT (Tailscale и подобное), 169.254/16
  # (метаданные облака), 192.0.0.0/24, 198.18.0.0/15 (диапазон для тестов
  # производительности -- а также обычный пул FakeIP у sing-box), multicast и
  # зарезервированное.
  filterConfig = pkgs.writeText "agent-vm-proxy.json" (builtins.toJSON {
    log = { level = "warn"; timestamp = true; };
    dns = {
      servers = [{ type = "local"; tag = "local"; }];
    };
    inbounds = [{
      type = "http";
      tag = "vm";
      listen = hostIp;
      listen_port = proxyPort;
    }];
    outbounds = [
      {
        type = "socks";
        tag = "throne";
        server = cfg.upstream.host;
        server_port = cfg.upstream.port;
      }
      # Только для исключения для корпоративного шлюза LLM ниже: прямо из
      # этого процесса хоста, так что соединение идёт по таблице маршрутов
      # хоста (OpenVPN tun0), а не по правилам Throne -- те основаны на
      # доменах, а Throne здесь видит только литерал IP.
      { type = "direct"; tag = "direct"; }
    ];
    route = {
      final = "throne";
      default_domain_resolver = "local";
      rules = [
        # Только IPv4: у гостя IPv6 выключен, а одно семейство адресов
        # упрощает проверку ниже.
        { action = "resolve"; strategy = "ipv4_only"; }
      ] ++ map
        # ЕДИНСТВЕННЫЕ приватные адреса назначения, до которых гость может
        # дотянуться: agentVm.privateAllow (корпоративный шлюз LLM для
        # opencode; значения -- в локальных настройках). Имя И разрешённый
        # адрес И порт должны совпасть ВСЕ, чтобы смена DNS не открыла VM
        # другой хост VPN. Поэтому правило -- `logical`/`and` (ревью
        # 2026-11-13): в обычном правиле sing-box поля domain и ip_cidr
        # объединяются по ИЛИ (документация route rule: "(domain || ... ||
        # ip_cidr) && (port)"), и запрос по одному только имени уходил в
        # direct, во что бы оно ни разрешилось. Если шлюз перенесут, адрес
        # придётся обновить следом (симптом: opencode в VM получает 403 от
        # прокси). Всё остальное приватное по-прежнему отклоняется ниже.
        (a: {
          type = "logical";
          mode = "and";
          rules = [
            { domain = [ a.domain ]; }
            { ip_cidr = [ "${a.ip}/32" ]; }
            { port = a.port; }
          ];
          action = "route";
          outbound = "direct";
        })
        cfg.privateAllow
      ++ [
        # IPv6 целиком: у гостя его нет, `resolve` выше даёт только IPv4, так
        # что сюда попадает лишь адрес-литерал в запросе ([::1],
        # [::ffff:127.0.0.1], NAT64...). Проверено вживую 2026-11-13: такие
        # литералы прокси и так отклонял (502), правило закрепляет это явно,
        # а не через поведение ip_is_private.
        { ip_version = 6; action = "reject"; }
        { ip_is_private = true; action = "reject"; }
        {
          ip_cidr = [
            "0.0.0.0/8"
            "100.64.0.0/10"
            "169.254.0.0/16"
            "192.0.0.0/24"
            "198.18.0.0/15"
            "224.0.0.0/3"
          ];
          action = "reject";
        }
      ];
    };
  });

  # Порты, которые хост открывает на 127.0.0.1 и пробрасывает в гостя.
  forwards = cfg.webPorts;
  # Защита от DNS rebinding (ревью 2026-11-13, проверено вживую: kandev и ttyd
  # отвечали 200 на запрос с чужим заголовком Host). Страница в браузере
  # хоста, чьё имя перепривязано на 127.0.0.1, иначе получала бы веб-интерфейс
  # kandev и терминал VM как «свой» origin. Поэтому проброс хоста ведёт не в
  # сам сервис, а в nginx гостя на порту +10000, который пропускает только
  # Host = 127.0.0.1/localhost и проксирует на loopback гостя; остальное -- 403.
  # Проверка стоит в госте, а не на хосте: nginx на хосте разбирал бы ответы
  # недоверенной VM. dsh проверяет Host сам (--trusted-host), его не трогаем.
  guardOffset = 10000;
  guarded = lib.filterAttrs (n: _: n != "dsh") forwards;
  # Порт гостя, куда приходит проброс хоста для сервиса `name`.
  guestPort = name: port: if guarded ? ${name} then port + guardOffset else port;

  # ---- Что гость видит на хосте (те же ПУТИ, что и на хосте) -------------
  # Пользователь гостя -- пользователь хоста (то же имя, uid, домашний
  # каталог), и каждая общая папка смонтирована по её пути на хосте. Именно
  # это одно правило даёт
  #   - общие сессии claude-code: он привязывает транскрипты к рабочему
  #     каталогу, так что /home/max/code/x должен быть /home/max/code/x в VM;
  #   - пути в логах/стектрейсах -- те, что открывает ваша IDE;
  # (та же идея, что использовала бывшая agent-sandbox, ветка `agent-sandbox`).
  home = config.users.users.${cfg.user}.home;
  # Каталог конфигурации Claude Code (обёртка `claude` задаёт
  # CLAUDE_CONFIG_DIR=~/.claude). У VM он СВОЙ, на её диске home.img.
  claudeDir = "${home}/.claude";
  miseInstalls = "${home}/.local/share/mise/installs";

  # Каталоги проектов, на запись, если не `ro`.
  projectMounts = map (m: { inherit (m) path; readOnly = m.ro; }) cfg.mounts;
  # Claude: с хостом на запись общий ТОЛЬКО ~/.claude/projects -- транскрипты
  # сессий (и память проектов), чтобы `--continue`/`--resume` видели одни и те
  # же беседы с обеих сторон (2026-11-13, решение по ревью).
  # До этого ~/.claude монтировался целиком на запись, а settings.json
  # прикрывался bind'ом «только чтение» внутри гостя, который root гостя
  # снимал; чистка ключей в claude-sync была чёрным списком и пропускала
  # `env.BASH_ENV`/`env.ANTHROPIC_BASE_URL` -- скомпрометированная VM получала
  # выполнение кода на хосте при следующем `claude`. Теперь settings.json,
  # .claude.json (MCP), .credentials.json, history хоста гость не видит вовсе:
  # - настройки VM -- её собственный ~/.claude/settings.json (claude-sync
  #   вливает ту же базу) + managed-settings ниже;
  # - логин в VM -- отдельный, один раз: `agent-vm claude`, затем /login
  #   (токен лежит на home.img, токен хоста в VM не попадает);
  # - CLAUDE.md хоста -- копия только для чтения через host-share
  #   (`agent-vm up` кладёт её туда, ссылка ниже в tmpfiles гостя).
  # Остаточный риск: транскрипт/память в projects/ может быть подделан VM и
  # прочитан хостовым `claude --continue` как контекст (docs/AGENT-VM.md).
  #
  # Общие НЕ ВСЕ проекты (ревью 2026-11-15). Пока VM получала ~/.claude/projects
  # хоста целиком, она (а) читала транскрипты всех сессий хоста, включая
  # проекты, которые в неё не смонтированы, и (б) могла писать в
  # projects/<любой проект>/memory -- память Claude подгружает в каждую новую
  # сессию сама, без --continue, то есть взломанная VM диктовала бы
  # инструкции хостовому агенту в чужом для неё проекте (например в этом
  # репозитории, который потом применяется через sudo).
  # Теперь VM монтирует ОТДЕЛЬНЫЙ каталог хоста ~/.claude/projects-vm (как свой
  # ~/.claude/projects). В нём лежат каталоги сессий только тех проектов,
  # которые и так смонтированы в VM (agentVm.mounts) или являются worktree'ами
  # kandev; в ~/.claude/projects хоста на их месте -- симлинки туда. Раскладку
  # ведёт `agent-vm` (share_sessions в bin/agent-vm: переносит каталог и ставит
  # ссылку при `up` и перед каждым `claude/opencode/shell`). Для смонтированных
  # проектов канал остаётся -- но там VM и так пишет в сами файлы проекта
  # (CLAUDE.md и т.п.), память к этому ничего не добавляет.
  # Каталог, а не список общих папок по одной: имя каталога сессий выводится из
  # пути проекта и появляется на лету, а набор virtiofs-папок фиксирован при
  # старте VM.
  claudeSessionsShared = "${claudeDir}/projects-vm";
  claudeMounts =
    [{ path = "${claudeDir}/projects"; source = claudeSessionsShared; readOnly = false; }]
    # То, что claude загружает как инструкции или код, -- с хоста только для
    # чтения (readOnly у virtiofsd -- настоящая стена, в отличие от bind'а в
    # госте): одни и те же skills/agents/commands/plugins с обеих сторон.
    ++ map (i: { path = "${claudeDir}/${i}"; readOnly = true; })
      [ "skills" "agents" "commands" "plugins" ];
  # Среды выполнения языков хоста (mise), только для чтения, как их
  # монтировала песочница.
  toolMounts = lib.optional cfg.miseInstalls { path = miseInstalls; readOnly = true; };

  # Секреты, которые VM может видеть: ОДИН каталог, только для чтения, по тому
  # же пути, что и на хосте (opencode.json указывает в него, так что конфиг
  # одинаков в обоих местах). Всё вне его остаётся на хосте. Кладите сюда
  # только файлы, потерю которых вы допускаете при взломе VM (docs/AGENT-VM.md,
  # "Риски"). Что VM отсюда читает:
  #   litellm-token     токен шлюза LLM (opencode.json), пока общий с хостом
  #   ssh/id_ed25519    СОБСТВЕННЫЙ ключ агента для git по ssh (не ваш!)
  #   gh-token          токен GitHub-аккаунта агента (gh, git по https)
  #   gitconfig         user.name/user.email агента вместо ваших
  # Последние три -- 2026-11-13, «задать нейронке её GitHub и ssh»: см.
  # programs.ssh и env.sh в госте ниже, write_gitconfig в bin/agent-vm.
  # Каталог, а не отдельные файлы: virtiofs делится целыми каталогами.
  secretsDir = "${home}/.config/agent-secrets";
  secretMounts = [{ path = secretsDir; readOnly = true; }];

  allMounts = projectMounts ++ claudeMounts ++ toolMounts ++ secretMounts;

  # Ревью 2026-11-02 (C2): virtiofsd работает от ROOT на хосте (supervisord в
  # microvm.nix) и без трансляции передаёт uid/gid гостя как есть. У гостя
  # sudo без пароля, так что root гостя мог бы создать файл setuid-root или
  # узел устройства (`mknod ... b 259 0`, 666) внутри общей папки на запись --
  # файл root на хосте. Защита, два слоя:
  # - сжать каждый uid/gid гостя до пользователя хоста (max / users), когда
  #   гость создаёт или меняет владельца (translate-*; файлы, принадлежащие
  #   max на хосте, по-прежнему читаются как 1000 в госте, неотображаемые id
  #   проходят как есть);
  # - убрать CAP_MKNOD у демона, чтобы узлы устройств вообще нельзя было
  #   создавать (одно сжатие оставило бы узел, принадлежащий max, но всё ещё
  #   сырое блочное устройство с режимом, выбранным гостем).
  # posixAcl должен быть выключен: virtiofsd отказывается от --posix-acl
  # вместе с --translate-* (проверяется assert'ом в microvm.nix). Цена: нет
  # POSIX ACL/xattr на общих папках, здесь не используются. Проверить вживую:
  # в госте `sudo chmod 4755 f` и `sudo mknod` в общей папке, затем `ls -l` /
  # отказ на хосте.
  hostUid = toString cfg.uid;
  hostGid = toString config.users.groups.${config.users.users.${cfg.user}.group}.gid;
  squashArgs = [
    "--translate-uid" "squash-guest:0:${hostUid}:4294967295"
    "--translate-gid" "squash-guest:0:${hostGid}:4294967295"
    "--modcaps=-mknod"
  ];
  mountShares = lib.imap0
    (i: m: {
      tag = "m${toString i}";
      # `source` -- когда каталог хоста лежит не по тому же пути, что точка
      # монтирования в госте (сессии Claude, claudeMounts).
      source = m.source or m.path;
      mountPoint = m.path;
      proto = "virtiofs";
      posixAcl = false;
      extraArgs = squashArgs;
      inherit (m) readOnly;
    })
    allMounts;

  # Предки точки монтирования, лежащие внутри домашнего каталога. systemd
  # создаёт отсутствующих родителей точек монтирования как root:root, а
  # ~/.local, принадлежащий root, ломает каждый инструмент, пишущий туда
  # (замечено на монтированиях podman в agent-sandbox) -- поэтому гость
  # создаёт их первым, с владельцем-пользователем (служба agent-mountpoints
  # ниже).
  ancestorsInHome = p:
    let
      segs = lib.filter (x: x != "") (lib.splitString "/" p);
      upTo = n: "/" + lib.concatStringsSep "/" (lib.take n segs);
    in
    lib.filter (d: lib.hasPrefix "${home}/" d) (map upTo (lib.range 1 (lib.length segs - 1)));
  mountParents = lib.unique (lib.concatMap (m: ancestorsInHome m.path) allMounts);

  dockerProxies = {
    http-proxy = proxyUrl;
    https-proxy = proxyUrl;
    no-proxy = noProxy;
  };
in
{
  options.agentVm = {
    enable = lib.mkEnableOption "the agent microVM (Docker for agents behind a filtering proxy)";

    user = lib.mkOption {
      type = lib.types.str;
      default = config.mainUser;
      defaultText = lib.literalExpression "config.mainUser";
      description = "Host user who may start/stop the VM (polkit) and owns the ssh key for `agent-vm shell`.";
    };

    uid = lib.mkOption {
      type = lib.types.int;
      default = 1000;
      description = "uid of the user inside the VM; must equal the host user's uid (virtiofs shows raw uids).";
    };

    mounts = lib.mkOption {
      default = [ ];
      description = ''
        Host directories mounted into the VM at the SAME path. Fixed at VM
        start (virtiofs shares are part of the qemu command line), so
        changing the list needs `nixos-rebuild switch` and `agent-vm down &&
        agent-vm up`. A directory that does not exist is created (owned by
        the user) -- virtiofsd refuses to start on a missing source.

        READ THIS: a read-write mount is a channel back to the host. The
        VM protects the host SYSTEM and your internal network, not these
        files, nor anything that later runs from them on the host: a
        planted .git/hooks/pre-commit, .envrc, mise.toml, a package.json
        script, an IDE task. Review `git diff` AND hooks before running
        things from a project the agent has written to, or mount it `ro`.
      '';
      type = lib.types.listOf (lib.types.submodule {
        options = {
          path = lib.mkOption { type = lib.types.str; example = "/home/max/code/my"; };
          ro = lib.mkOption { type = lib.types.bool; default = false; };
          exclude = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            example = [ "secrets" "app/config/prod" ];
            description = ''
              Subdirectories of `path` (relative paths) that the VM must not
              see at all: they appear EMPTY. The wall is on the host -- the
              virtiofsd unit gets `InaccessiblePaths=` for them -- not in the
              guest: the guest has passwordless sudo and would simply unmount
              a tmpfs laid over the directory. A missing directory is
              ignored. Applies after `agent-vm down && up` (the unit is not
              restarted by `switch`).
            '';
          };
        };
      });
    };

    autoModeAllow = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "Reading files under /home/max/code/work/acme/app/config/keys and /home/max/code/work/acme/bruno-collections is allowed: test credentials of the project, mounted read-only" ];
      description = ''
        Prose rules for the `autoMode.allow` list of the Claude Code
        classifier inside the VM (managed settings of the guest). Use it for
        project directories with TEST credentials (mount them `ro` in
        `mounts` first): in SENTINEL-1406 (2026-11-24) the classifier refused
        `ls app/config/keys` and `bruno-collections` and the agent sat idle
        for two hours. Rules are plain sentences, not patterns; the built-in
        defaults are kept (`$defaults`). It is a hint to the classifier, not
        a wall: the wall is the read-only mount.
      '';
    };

    privateAllow = lib.mkOption {
      default = [ ];
      description = ''
        The ONLY private (RFC1918/VPN) destinations the VM may reach through
        the filtering proxy, e.g. a corporate LLM gateway. Name, resolved
        address and port must all match. They are reached straight from the
        host (its routing table, VPN included), not through Throne.
      '';
      type = lib.types.listOf (lib.types.submodule {
        options = {
          domain = lib.mkOption { type = lib.types.str; example = "llm.acme.example"; };
          ip = lib.mkOption { type = lib.types.str; example = "10.0.0.2"; };
          port = lib.mkOption { type = lib.types.port; default = 443; };
        };
      });
    };

    timezone = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = config.time.timeZone;
      defaultText = lib.literalExpression "config.time.timeZone";
      description = "Time zone inside the VM (hosts/common.nix sets it to the proxy exit node's zone).";
    };

    kandevTasksDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/max/code/work/acme/.worktrees";
      description = ''
        Where kandev keeps the worktrees of its tasks. Must lie inside a
        read-write entry of `mounts`: then the worktrees are on the host too
        (git branch, IDE, `git worktree list` work there). null: they stay
        in the VM's own ~/.kandev/tasks.
      '';
    };

    miseInstalls = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Mount the host's mise runtimes (~/.local/share/mise/installs) read-only, as agent-sandbox does.";
    };

    services = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run PostgreSQL 16 and Redis in the VM from boot as Docker containers (loopback, data on their own disks).";
    };
    servicesDiskMiB = lib.mkOption { type = lib.types.int; default = 10 * 1024; description = "Size of the Postgres data disk."; };

    vcpu = lib.mkOption { type = lib.types.int; default = 4; };
    memoryMiB = lib.mkOption { type = lib.types.int; default = 8192; };
    dockerDiskMiB = lib.mkOption {
      type = lib.types.int;
      default = 40 * 1024;
      description = "Size of the sparse image under /var/lib/docker in the guest.";
    };
    homeDiskMiB = lib.mkOption {
      type = lib.types.int;
      # 20 -> 30 ГБ (2026-11-13): home.img заполнился целиком (кэши npm/npx
      # ~7.7 ГБ, go-build 3.4 ГБ, mise 5.2 ГБ), `npm install -g` оборвался на
      # ENOSPC и испортил установки claude/opencode в ~/.npm-global.
      default = 30 * 1024;
      description = ''
        Size of the sparse image mounted as the guest home. Only grows: an
        existing image is extended before the VM starts and the guest grows
        the filesystem on mount; shrinking needs a new image.
      '';
    };
    dockerImages = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "postgres:16-alpine" "redis" "harbor.example.com/team/*" ];
      description = ''
        Host images (podman/docker) that `agent-vm up` copies into the VM's
        Docker; `agent-vm docker-load` with no arguments does the same. Shell
        globs; a name without a tag means all of its tags. Copied, not shared:
        the VM has its own Docker, so images rebuilt on the host arrive on the
        next `up`/`docker-load` (unchanged ones are skipped). Lives here, not in
        ~/.config, for the same reason as `mounts`: one place for what the VM
        gets from the host. Mainly for private-registry images, which the VM
        cannot pull itself (no registry login inside).
      '';
    };

    registryMirror = lib.mkOption {
      default = null;
      description = ''
        Pull-through cache of a PRIVATE Docker registry on the host: the VM
        pulls images with a plain `docker pull <registry>/<path>` and never
        sees any registry credentials. The request goes through the host,
        which uses the login it already has (`docker login`, read from
        `dockerConfig` when the registry service starts -- re-login on the
        host, then `systemctl restart docker-registry`). Only paths from
        `allow` are served (an nginx in front of the registry, GET/HEAD
        only), so a compromised VM cannot pull other repositories of that
        registry with the host user's rights.

        How: the guest resolves the registry name to the host bridge address
        (/etc/hosts), its Docker daemon bypasses the filtering proxy for it
        and treats it as an insecure (plain HTTP, bridge-only) registry. A
        side effect: `curl https://<registry>` from the VM goes to the host
        too and fails -- API calls to that registry from the VM are not
        supported, only `docker pull`.
      '';
      type = lib.types.nullOr (lib.types.submodule {
        options = {
          host = lib.mkOption { type = lib.types.str; example = "harbor.acme.example"; };
          allow = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            example = [ "team" "libs/base" ];
            description = "Repository path prefixes (the part after the registry name) the VM may pull: `team` allows `<host>/team/*`.";
          };
          dockerConfig = lib.mkOption {
            type = lib.types.str;
            default = "${config.users.users.${cfg.user}.home}/.docker/config.json";
            defaultText = lib.literalExpression "\"\${home of agentVm.user}/.docker/config.json\"";
            description = "Host docker config with the login for `host` (`docker login --compat-auth-file ~/.docker/config.json <host>`, README, section on secrets). Read by root when the service starts; the credentials go to a root-only file in /run, never to the Nix store.";
          };
        };
      });
    };

    upstream = {
      host = lib.mkOption { type = lib.types.str; default = "127.0.0.1"; };
      port = lib.mkOption {
        type = lib.types.port;
        default = 2080;
        description = "Throne's mixed (SOCKS+HTTP) inbound; 2080 is what it listens on here (checked 2026-10-30).";
      };
    };

    webPorts = lib.mkOption {
      type = lib.types.attrsOf lib.types.port;
      default = {
        kandev = 38429; # тот же порт, что у `kandev start --backend-port` в песочнице
        terminal = 7681; # ttyd
        dsh = 3080; # dsh web (socat в госте -> 127.0.0.1:3081, см. dshWebLoopback)
      };
      description = ''
        name -> port. Each is served in the guest and reachable on the
        host as http://127.0.0.1:<port> (loopback only, host-initiated).
        Every port except `dsh` (which validates Host itself) is reached
        through a Host-checking nginx in the guest on <port>+10000.
      '';
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [ {
    assertions = lib.optional (cfg.registryMirror != null) {
        assertion = lib.all (p: builtins.match "[a-z0-9._/-]+" p != null) cfg.registryMirror.allow;
        message = "agentVm.registryMirror.allow: only lowercase letters, digits and . _ / - (the values go into an nginx regex)";
      } ++ map
      (m: {
        assertion = lib.all (e: e != "" && !(lib.hasPrefix "/" e) && !(lib.hasInfix ".." e)) m.exclude;
        message = "agentVm.mounts[${m.path}].exclude: only relative paths without `..` are allowed";
      })
      cfg.mounts ++ [
      {
        # Файрвол ниже -- сырой iptables в extraCommands; на бэкенде nftables
        # правила молча не применились бы, и гость видел бы хост и LAN.
        assertion = !config.networking.nftables.enable;
        message = "agent-vm.nix writes raw iptables rules (networking.firewall.extraCommands); port them before enabling networking.nftables.";
      }
      {
        assertion = lib.all (p: p + guardOffset < 65536) (lib.attrValues guarded);
        message = "agentVm.webPorts: guarded ports must be below ${toString (65536 - guardOffset)} (nginx listens on port+${toString guardOffset} in the guest).";
      }
      {
      assertion = cfg.kandevTasksDir == null
        || lib.any (m: !m.ro && lib.hasPrefix "${m.path}/" "${cfg.kandevTasksDir}/") cfg.mounts;
      message = "agentVm.kandevTasksDir must lie inside a read-write entry of agentVm.mounts (otherwise the worktrees are not on the host).";
      }
    ];

    # ---- Сеть на хосте: мост + tap, ничего не маршрутизируется -----------
    # systemd-networkd только для этих двух связей: NetworkManager сохраняет
    # всё остальное (ему велено их игнорировать), юниты networkd сопоставляют
    # только по имени интерфейса.
    systemd.network.enable = true;
    # NetworkManager здесь -- поставщик network-online; networkd не должен
    # задерживать загрузку, ожидая связь, которой он не управляет.
    systemd.network.wait-online.enable = false;
    networking.networkmanager.unmanaged = [ "interface-name:${bridge}" "interface-name:${tap}" ];

    systemd.network.netdevs."30-${bridge}".netdevConfig = {
      Kind = "bridge";
      Name = bridge;
    };
    systemd.network.networks."30-${bridge}" = {
      matchConfig.Name = bridge;
      address = [ "${hostIp}/24" ];
      networkConfig = {
        # У моста нет несущей, пока к нему не присоединится tap VM; адрес
        # прокси нужен всё равно.
        ConfigureWithoutCarrier = true;
        LinkLocalAddressing = "no";
        IPv6AcceptRA = false;
        # Подстраховка рядом с правилами файрвола ниже: ядро не
        # пересылает пакеты, пришедшие на эту связь.
        IPv4Forwarding = false;
        IPv6Forwarding = false;
      };
    };
    systemd.network.networks."31-${tap}" = {
      matchConfig.Name = tap;
      networkConfig = {
        Bridge = bridge;
        LinkLocalAddressing = "no";
      };
    };

    # ---- Файрвол хоста: весь смысл дизайна --------------------------------
    # Файрвол NixOS здесь на бэкенде iptables (проверено: networking
    # .nftables.enable = false), политика FORWARD ACCEPT. Podman/libvirt
    # добавляют собственные правила FORWARD только для своих подсетей, которые
    # не совпадают с agentbr.
    #
    # INPUT: глобальные allowedTCPPorts этого хоста (ssh, LocalSend,
    # KDE Connect...) действуют на КАЖДЫЙ интерфейс, включая agentbr, поэтому
    # явный переход в agentvm-in должен идти ДО цепочки nixos-fw.
    # Проходят только ответы на соединения, начатые хостом (conntrack), и НОВЫЙ
    # TCP на hostIp:proxyPort. ICMP, DNS, DHCP, всё остальное, что начинает
    # гость, отбрасывается.
    # FORWARD: ничего не входит в agentbr и не выходит из него (у гостя нет
    # шлюза, но скомпрометированный гость может его задать).
    networking.firewall.extraCommands = ''
      iptables -D INPUT -i ${bridge} -j agentvm-in 2>/dev/null || true
      iptables -F agentvm-in 2>/dev/null || iptables -N agentvm-in
      # Ответы на соединения, которые открыл ХОСТ (ssh в гостя, проброс портов),
      # тоже возвращаются через agentbr. Без этой строки их отбрасывало ниже, и
      # `agent-vm up` ждал ssh вечно (найдено вживую 2026-10-30: ARP
      # разрешился, TCP SYN-ACK от гостя исчез).
      # Только ESTABLISHED/RELATED: соединение, которое начинает гость, -- NEW.
      iptables -A agentvm-in -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
      iptables -A agentvm-in -p tcp -d ${hostIp} --dport ${toString proxyPort} -j ACCEPT
      ${lib.optionalString (cfg.registryMirror != null) ''
        # Зеркало образов (registryMirror): 80 -- сам nginx; 443 закрыт
        # ЯВНЫМ отказом, иначе docker сперва ждёт тайм-аут DROP'а на https,
        # и только потом откатывается на http (insecure-registries).
        iptables -A agentvm-in -p tcp -d ${hostIp} --dport 80 -j ACCEPT
        iptables -A agentvm-in -p tcp -d ${hostIp} --dport 443 -j REJECT --reject-with tcp-reset
      ''}      iptables -A agentvm-in -j DROP
      iptables -I INPUT 1 -i ${bridge} -j agentvm-in

      iptables -D FORWARD -i ${bridge} -j DROP 2>/dev/null || true
      iptables -D FORWARD -o ${bridge} -j DROP 2>/dev/null || true
      iptables -I FORWARD 1 -i ${bridge} -j DROP
      iptables -I FORWARD 1 -o ${bridge} -j DROP

      ip6tables -D INPUT -i ${bridge} -j DROP 2>/dev/null || true
      ip6tables -D FORWARD -i ${bridge} -j DROP 2>/dev/null || true
      ip6tables -D FORWARD -o ${bridge} -j DROP 2>/dev/null || true
      ip6tables -I INPUT 1 -i ${bridge} -j DROP
      ip6tables -I FORWARD 1 -i ${bridge} -j DROP
      ip6tables -I FORWARD 1 -o ${bridge} -j DROP
    '';
    networking.firewall.extraStopCommands = ''
      iptables -D INPUT -i ${bridge} -j agentvm-in 2>/dev/null || true
      iptables -F agentvm-in 2>/dev/null || true
      iptables -X agentvm-in 2>/dev/null || true
      iptables -D FORWARD -i ${bridge} -j DROP 2>/dev/null || true
      iptables -D FORWARD -o ${bridge} -j DROP 2>/dev/null || true
      ip6tables -D INPUT -i ${bridge} -j DROP 2>/dev/null || true
      ip6tables -D FORWARD -i ${bridge} -j DROP 2>/dev/null || true
      ip6tables -D FORWARD -o ${bridge} -j DROP 2>/dev/null || true
    '';

    # ---- Фильтрующий прокси ----------------------------------------------
    systemd.services.agent-vm-proxy = {
      description = "agent-vm: filtering HTTP proxy in front of Throne (drops private/special IPs)";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-networkd.service" "network.target" ];
      wants = [ "systemd-networkd.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.sing-box}/bin/sing-box run -c ${filterConfig}";
        # Адрес моста может быть ещё не поднят при загрузке (networkd
        # конкурирует с этим юнитом): быстро повторять, а не упорядочивать
        # относительно адреса.
        Restart = "always";
        RestartSec = 2;
        DynamicUser = true;
        # Усиление защиты: ему нужно только привязаться к одному локальному
        # адресу и говорить по TCP/UDP (DNS) наружу и с Throne на loopback, плюс
        # netlink (см. ниже).
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        # AF_NETLINK обязателен: sing-box открывает сокет netlink при старте
        # (монитор интерфейсов). Без него юнит умирал за 50 мс и перезапускался
        # каждые 2 с вечно (найдено вживую 2026-10-30; воспроизведено через
        # systemd-run --user -p RestrictAddressFamilies=...).
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK" ];
        CapabilityBoundingSet = "";
        SystemCallFilter = [ "@system-service" ];
      };
    };

    # ---- Ключ ssh для `agent-vm shell` (только хост -> гость) -------------
    # ЗАКРЫТЫЙ ключ остаётся на хосте; гость получает только открытую половину
    # через общую папку virtiofs только для чтения. У гостя нет конфигурации
    # клиента ssh и нет сети, чтобы ею пользоваться.
    systemd.services.agent-vm-ssh-key = {
      description = "agent-vm: ssh key pair for host -> guest shell";
      wantedBy = [ "multi-user.target" ];
      before = [ "microvm@agent.service" ];
      path = [ pkgs.openssh pkgs.coreutils ];
      serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
      script = ''
        install -d -m755 ${stateDir}
        # share/ принадлежит пользователю: `agent-vm up` пишет туда
        # отфильтрованный gitconfig. authorized_keys принадлежит тому же uid,
        # что и пользователь гостя, чего и требует StrictModes у sshd.
        install -d -m755 -o ${cfg.user} ${stateDir}/share
        # Копия CLAUDE.md хоста для VM (пишет `agent-vm up`).
        install -d -m755 -o ${cfg.user} ${stateDir}/share/claude
        if [ ! -f ${stateDir}/id_ed25519 ]; then
          ssh-keygen -q -t ed25519 -N "" -C agent-vm -f ${stateDir}/id_ed25519
        fi
        chown ${cfg.user} ${stateDir}/id_ed25519
        chmod 600 ${stateDir}/id_ed25519
        install -m644 -o ${cfg.user} ${stateDir}/id_ed25519.pub ${stateDir}/share/authorized_keys
      '';
    };

    # ---- Проброс портов хост -> гость (доступ из браузера) ----------------
    # Только loopback, один юнит сокета на порт; соединение устанавливает
    # ХОСТ, так что файрвол направления гость -> хост остаётся закрытым.
    systemd.sockets = lib.mapAttrs'
      (name: port: lib.nameValuePair "agent-vm-fwd-${name}" {
        wantedBy = [ "sockets.target" ];
        listenStreams = [ "127.0.0.1:${toString port}" ];
      })
      forwards;
    # `agent-vm up/down` без sudo: только этот один юнит, ничего больше.
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "microvm@agent.service" &&
            subject.user == "${cfg.user}") {
          return polkit.Result.YES;
        }
      });
    '';

    # Исключённые подкаталоги (mounts[].exclude): стена на хосте. Юнит
    # microvm-virtiofsd@agent -- ОДИН на все общие папки VM (supervisord внутри),
    # так что пространство имён монтирования с InaccessiblePaths действует на
    # все демоны сразу; для остальных папок это безвредно, путь внутри них
    # просто не лежит. Дополнение юнита -- штатный drop-in microvm.nix
    # (overrideStrategy = asDropin в nixos-modules/host). Префикс `-`: нет
    # каталога -- не ошибка запуска. systemd подменяет каталог пустым узлом,
    # поэтому root гостя (sudo) не может его "размонтировать" -- он не
    # управляет хостом. Вживую проверить: `agent-vm shell ls -la <путь>` пусто.
    systemd.services."microvm-virtiofsd@agent".serviceConfig.InaccessiblePaths =
      lib.concatMap (m: map (e: "-${m.path}/${e}") m.exclude) cfg.mounts;
    # virtiofsd не стартует при отсутствующем источнике, и один
    # отсутствующий каталог держал бы всю VM выключенной: создаём их
    # (с владельцем-пользователем). Ревью 2026-11-02 (H1): правила должны
    # покрывать и ПРЕДКОВ внутри домашнего каталога (mountParents) --
    # systemd-tmpfiles создаёт отсутствующих родителей пути `d` как
    # root:root, поэтому на свежей машине ~/.config и ~/.local становились
    # принадлежащими root раньше, чем отрабатывал home-manager, и
    # HM/DMS/claude-use (тогда ещё был) падали с EACCES. Режим -- `-` намеренно: при явном
    # режиме `d` также делает chmod СУЩЕСТВУЮЩЕГО каталога (он сбрасывал
    # chmod 700, который ставил claude-use); `-` применяет умолчание 0755
    # только при создании. Владение всё равно обеспечивается, что нам здесь и
    # нужно.
    systemd.tmpfiles.rules =
      map (d: "d ${d} - ${cfg.user} users -") (mountParents ++ map (m: m.source or m.path) allMounts)
      # Двойник на хосте для bind-монтирования VM (см. ExecStartPre у kandev
      # ниже): git в VM записывает пути worktree как ~/.kandev/tasks/<...>, эта
      # ссылка делает те же пути действительными на хосте. `L` без `+` никогда
      # не заменяет существующий файл/каталог (например задачи настоящего
      # kandev хоста).
      ++ lib.optionals (cfg.kandevTasksDir != null) [
        "d ${home}/.kandev 0700 ${cfg.user} users -"
        "L ${home}/.kandev/tasks - - - - ${cfg.kandevTasksDir}"
      ];

    environment.systemPackages = [
      (pkgs.writeShellScriptBin "agent-vm" ''
        export AGENT_VM_STATE_DIR=${stateDir}
        export AGENT_VM_GUEST_IP=${guestIp}
        export AGENT_VM_USER=${cfg.user}
        export AGENT_VM_HOME=${home}
        export AGENT_VM_MOUNTS='${lib.concatStringsSep "\n" (map (m: m.path) projectMounts)}'
        export AGENT_VM_DOCKER_IMAGES=${lib.escapeShellArg (lib.concatStringsSep "\n" cfg.dockerImages)}
        export AGENT_VM_PORTS='${lib.concatStringsSep " " (lib.mapAttrsToList (n: p: "${n}=${toString p}") forwards)}'
        # jq: разбор JSON сессий opencode в opencode_sync (bin/agent-vm)
        export PATH=${lib.makeBinPath [ pkgs.openssh pkgs.coreutils pkgs.curl pkgs.jq ]}:$PATH
        exec ${pkgs.bash}/bin/bash ${../../bin/agent-vm} "$@"
      '')
    ];

    # ---- Сама VM ---------------------------------------------------------
    microvm.vms.agent = {
      autostart = false;
      restartIfChanged = false;
      config = { pkgs, utils, ... }:
        let
          claudeCode = pkgs.callPackage ./packages/claude-code.nix { };
          base = claudeCode.permissions;
          # Что VM добавляет поверх правил хоста. VM -- то место, где агент
          # должен запускать контейнеры и ставить вещи, а её граница --
          # гипервизор + прокси, а не эти запросы. Правила про ДАННЫЕ в
          # смонтированных папках проектов остаются как на хосте:
          # разрушающая команда git или push здесь так же плохи, как там.
          vmAllow = [
            "Bash(docker:*)" "Bash(docker-compose:*)" "Bash(podman:*)"
            "Bash(sudo:*)" "Bash(systemctl:*)" "Bash(journalctl:*)"
            "Bash(psql:*)" "Bash(redis-cli:*)" "Bash(pg_dump:*)"
          ];
          npmPrefix = "${home}/.npm-global";
          # Агенты, которые ставятся и обновляются из npm (agent-npm-install
          # ниже): имя бинаря -> пакет.
          # Ключ -- имя ПАКЕТА (проверка «уже стоит» -- по каталогу пакета,
          # а не по бинарю: у opencode v1 и v2 один бинарь `opencode`).
          npmAgents = {
            claude = "@anthropic-ai/claude-code";
            # v2 (@opencode/cli), не v1 (opencode-ai) -- 2026-11-13, как на хосте
            # (modules/home/mise.nix, opencodeNpm).
            opencode = "@opencode/cli";
          };
          # Плагин моделей шлюза для opencode.json -- заранее, а не установкой
          # самого opencode при первом запуске (почему -- modules/home/mise.nix,
          # opencodeNpm). Отдельно от npmAgents: его версия закреплена
          # (opencode.litellmPluginVersion, modules/nixos/opencode.nix), и
          # `agent-vm update` его не трогает.
          litellmPlugin = "opencode-plugin-litellm";
          litellmPluginVersion = config.opencode.litellmPluginVersion;
          # dsh web отказывается от не-loopback --host ("would expose remote code
          # execution to the network"), поэтому слушает 127.0.0.1:3081, а socat
          # выставляет его на 0.0.0.0:3080 для проброса порта хоста;
          # --trusted-host -- заголовок Host, который шлёт браузер.
          dshLoopbackPort = 3081;
          dshCoreMarker = "${npmPrefix}/.dsh-plugins-core";
          vmPermissions = {
            allow = base.allow ++ vmAllow;
            # Как на хосте: спрашивают только git push/reset --hard/clean.
            # (docker/podman на хосте -- ask, здесь -- allow, vmAllow.)
            ask = lib.subtractLists vmAllow base.ask;
            # sudo разрешён выше, поэтому уходит из списка deny; секреты и
            # правила массового удаления остаются (монтирования -- файлы хоста).
            deny = lib.subtractLists [ "Bash(sudo:*)" ] base.deny;
          };
        in
        {
        system.stateVersion = "24.05";

        # Managed settings Claude Code, локальные для VM (/etc -- собственный
        # у гостя, никогда не общий). allowManagedPermissionRulesOnly делает
        # ЭТО единственным источником правил allow/ask/deny: списки из
        # ~/.claude/settings.json VM (туда claude-sync вливает базу хоста) и из
        # .claude/settings.json проектов сливаются со всеми остальными
        # областями, а allow не может перебить ask, так что ослабить через
        # другой файл невозможно. defaultMode и т.п. по-прежнему приходят из
        # базы. Задокументированное поведение:
        # https://code.claude.com/docs/en/managed-settings.md
        # Каталог ~/.claude у VM свой (см. claudeMounts): настройки хоста она
        # не видит и изменить не может.

        # Конфиг opencode (корпоративный шлюз LLM, модели): копия opencode.json
        # из локальных настроек на момент сборки (modules/nixos/opencode.nix),
        # а в домашнем каталоге VM -- ГЛОБАЛЬНЫЙ конфиг ~/.config/opencode/
        # opencode.json, симлинк на /etc. Не через OPENCODE_CONFIG (так было
        # до 2026-11-13): kandev сам задаёт opencode свою OPENCODE_CONFIG (временный
        # файл с MCP; kdlbs/kandev mcpconfig/passthrough.go) и тем перекрывал
        # наш -- в kandev были видны только модели opencode по умолчанию.
        # Свою переменную opencode сливает ПОВЕРХ глобального конфига, так что
        # глобальный переживает и kandev, и обычный запуск. Токен --
        # {file:~/.config/agent-secrets/...}, папка смонтирована только на чтение.
        environment.etc."opencode/opencode.json" = lib.mkIf (config.opencode.configFile != null) {
          source = config.opencode.configFile;
        };
        systemd.tmpfiles.rules = [
          # `-` вместо режима: не трогать права существующих каталогов (тот же
          # урок, что у mountParents на хосте).
          "d ${home}/.config - ${cfg.user} users -"
          # CLAUDE.md хоста (глобальные инструкции), только для чтения:
          # `agent-vm up` копирует его в host-share. Нет файла на хосте --
          # ссылка битая, claude считает, что CLAUDE.md нет.
          "L+ ${claudeDir}/CLAUDE.md - - - - /mnt/host-share/claude/CLAUDE.md"
        ] ++ lib.optionals (config.opencode.configFile != null) [
          "d ${home}/.config/opencode - ${cfg.user} users -"
          "L+ ${home}/.config/opencode/opencode.json - - - - /etc/opencode/opencode.json"
        ];

        environment.etc."claude-code/managed-settings.json".text = builtins.toJSON ({
          allowManagedPermissionRulesOnly = true;
          permissions = vmPermissions;
          # Формат -- https://code.claude.com/docs/en/auto-mode-config:
          # списки прозаических правил, "$defaults" сохраняет встроенные.
          # Проектные .claude/settings.json классификатор не читает, поэтому
          # правило живёт здесь (managed), а не в проекте.
        } // lib.optionalAttrs (cfg.autoModeAllow != [ ]) {
          autoMode.allow = [ "$defaults" ] ++ cfg.autoModeAllow;
        });

        microvm = {
          hypervisor = "qemu";
          vcpu = cfg.vcpu;
          mem = cfg.memoryMiB;
          # RAM обратно хосту (2026-11-02): qemu никогда не возвращает
          # затронутую гостем память, поэтому VM сидела на хосте на полных 8 ГБ,
          # пока гость использовал 2.6 ГБ (остальное -- страничный кэш гостя).
          # balloon в QEMU также включает free page reporting -- страницы,
          # которые освобождает гость, возвращаются хосту (options.nix в
          # microvm.nix). Страничный кэш не «свободен», отсюда таймер
          # drop-caches ниже.
          balloon = true;
          interfaces = [{
            type = "tap";
            id = tap;
            mac = "02:00:00:a6:00:01";
          }];
          shares = [
            {
              # /nix/store хоста: корень гостя строится из него, образ тянуть не
              # нужно (та же идея, что у agent-sandbox). readOnly заставляет сам
              # virtiofsd передавать --readonly. НЕ необязательно: virtiofsd
              # работает от root на хосте, а microvm.nix монтирует /nix/store
              # только для чтения (bind) ВНУТРИ гостя, тогда как его исходное
              # монтирование /nix/.ro-store остаётся доступным на запись -- без
              # этого флага root в госте мог бы переписать store хоста.
              tag = "ro-store";
              source = "/nix/store";
              mountPoint = "/nix/.ro-store";
              proto = "virtiofs";
              posixAcl = false;
              extraArgs = squashArgs;
              readOnly = true;
            }
            {
              # authorized_keys, отфильтрованный gitconfig, пароль ttyd и
              # копия CLAUDE.md хоста (agent-vm up).
              tag = "host-share";
              source = "${stateDir}/share";
              mountPoint = "/mnt/host-share";
              proto = "virtiofs";
              posixAcl = false;
              extraArgs = squashArgs;
              readOnly = true;
            }
          ] ++ mountShares;
          volumes = [
            { image = "docker.img"; mountPoint = "/var/lib/docker"; size = cfg.dockerDiskMiB; }
            { image = "home.img"; mountPoint = home; size = cfg.homeDiskMiB; }
            # /tmp на диске, а не в корне на tmpfs (= RAM гостя, а через неё RAM
            # хоста): остатки каталогов go-build и тестовые БД агентов держали
            # там ~1.1 ГБ RAM (2026-11-02). Разреженный образ, очищается при
            # загрузке (boot.tmp.cleanOnBoot ниже).
            { image = "tmp.img"; mountPoint = "/tmp"; size = 20480; }
            # Своп гостя (файл на томе -- swapDevices ниже). 2026-11-25, за
            # один день ДВАЖДЫ: рабочая нагрузка (kandev ~1-2 ГБ + несколько
            # процессов opencode по 150-400 МБ + кэш) упиралась в потолок 8 ГБ
            # БЕЗ свопа, и ядро гостя убивало systemd --user, dbus, kandev и
            # opencode -- «терминал завис, kandev не открывается», VM
            # перезапускали руками. Своп превращает пик в замедление, а не в
            # смерть служб; выгруженные страницы уходят в файл образа,
            # освобождая RAM qemu на ХОСТЕ -- своп хоста выгружал бы qemu
            # целиком и тормозил ВСЁ в VM (суточный запуск 2026-11-24 до него
            # и дошёл: 1.5 ГБ swap peak у юнита). Файл на ext4, а не раздел:
            # microvm.nix создаёт тома только с файловой системой
            # (nixos-modules/microvm/options.nix), сырого блочного устройства
            # под mkswap он не даёт; swapfile на ext4 поддерживается штатно
            # (swapDevices.*.size создаёт файл сам). Размер тома меньше
            # заявленного свопа не проверяется -- следить, что swapDevices
            # ниже помещается.
            { image = "swap.img"; mountPoint = "/var/lib/agent-swap"; size = 8192; }
          ] ++ lib.optionals cfg.services [
            # Данные Postgres / Redis (ниже): корень гостя -- tmpfs,
            # поэтому без диска каждый `down` сбрасывал бы базы данных.
            { image = "postgres.img"; mountPoint = "/var/lib/postgresql"; size = cfg.servicesDiskMiB; }
            { image = "redis.img"; mountPoint = "/var/lib/redis-agent"; size = 2048; }
          ];
        };

        # Рост дисков после увеличения homeDiskMiB/dockerDiskMiB: microvm.nix
        # создаёт образ только если его нет (lib/volumes.nix), существующий не
        # трогает. Файл дорастает на хосте (ExecStartPre у microvm@agent ниже),
        # а ext4 растягивает systemd-growfs при монтировании (x-systemd.growfs;
        # онлайн-рост ext4 безопасен).
        fileSystems.${home}.autoResize = true;
        fileSystems."/var/lib/docker".autoResize = true;

        # См. том swap.img выше (там, зачем своп в VM). Точка монтирования
        # содержит своп-файл, а не данные: ничего автоизменяемого в нём нет.
        # Порядок с монтированием тома обеспечен сам: служба mkswap-*, которую
        # NixOS генерирует для своп-файла с size, имеет RequiresMountsFor
        # каталога (nixos/modules/config/swap.nix), а своп-юнит из fstab её
        # подтягивает. Пересоздаётся файл только при смене size.
        swapDevices = [{ device = "/var/lib/agent-swap/swapfile"; size = 7800; }];

        # Статический адрес, без шлюза, без DNS-сервера: единственное, что
        # достижимо за пределами этого хоста, -- прокси. IPv6 выключен (прокси
        # разрешает только IPv4).
        networking.useDHCP = false;
        networking.useNetworkd = true;
        networking.enableIPv6 = false;
        systemd.network.networks."20-lan" = {
          matchConfig.MACAddress = "02:00:00:a6:00:01";
          address = [ "${guestIp}/24" ];
          networkConfig.LinkLocalAddressing = "no";
        };
        networking.proxy = {
          default = proxyUrl;
          noProxy = noProxy;
        };
        # networking.proxy достаёт только до оболочек (environment.variables), но
        # не до юнитов systemd: kandev (индекс плагинов на github.io), dsh-install
        # (npm) и подобные не имеют ни DNS, ни маршрута, поэтому без этого они
        # падают с "lookup ...: no such host" (найдено вживую 2026-10-30).
        # globalEnvironment = DefaultEnvironment каждого системного юнита. Go
        # читает имена и в верхнем, и в нижнем регистре.
        systemd.globalEnvironment = {
          HTTP_PROXY = proxyUrl; HTTPS_PROXY = proxyUrl; ALL_PROXY = proxyUrl; NO_PROXY = noProxy;
          http_proxy = proxyUrl; https_proxy = proxyUrl; all_proxy = proxyUrl; no_proxy = noProxy;
        };
        # Всё достижимо только с моста; файрвол гостя по-прежнему закрывает все
        # порты, кроме служебных.
        # Для сервисов за проверкой Host открыт только порт nginx (+10000), сам
        # сервис с моста недостижим.
        networking.firewall.allowedTCPPorts = [ 22 ] ++ lib.mapAttrsToList guestPort forwards;

        # Проверка заголовка Host перед kandev/ttyd (см. guardOffset выше).
        # Сервер по умолчанию отвечает 403 на любой другой Host; «свой» сервер
        # проксирует на loopback, с WebSocket (терминал, живые обновления
        # kandev) и без буферизации/лимитов -- это локальный канал, а не
        # публичный сайт. Сервису передаётся Host = <проверенное имя>:<порт на
        # хосте> -- то, что видит браузер: ttyd/kandev сверяют с ним Origin.
        # Не $http_host: его отвергает проверка конфига (gixy, host_spoofing),
        # а $host здесь уже ограничен server_name.
        services.nginx = {
          enable = true;
          virtualHosts = {
            "agent-vm-reject" = {
              default = true;
              listen = lib.mapAttrsToList (_: p: { addr = "0.0.0.0"; port = p + guardOffset; }) guarded;
              locations."/".return = "403";
            };
          } // lib.mapAttrs'
            (name: p: lib.nameValuePair "agent-vm-guard-${name}" {
              serverName = "127.0.0.1";
              serverAliases = [ "localhost" ];
              listen = [{ addr = "0.0.0.0"; port = p + guardOffset; }];
              locations."/" = {
                proxyPass = "http://127.0.0.1:${toString p}";
                proxyWebsockets = true;
                extraConfig = ''
                  proxy_set_header Host $host:${toString p};
                  proxy_read_timeout 1d;
                  proxy_send_timeout 1d;
                  proxy_buffering off;
                  proxy_request_buffering off;
                  client_max_body_size 0;
                '';
              };
            })
            guarded;
        };

        # Тот же OOMScoreAdjust, что у ttyd (см. комментарий там): nginx -- это
        # единственный путь к kandev/терминалу из браузера хоста, без него
        # вместо страниц 502/висящий коннект. Модуль nginx не открывает
        # serviceConfig наружу -- поверх его юнита.
        systemd.services.nginx.serviceConfig.OOMScoreAdjust = -500;

        # Страховка от форк-штормов (инцидент шимов mise, 2026-11-25: цепочки
        # mise по ~11 МБ каждая убили VM на 1574-м процессе). Гость убивает
        # себя памятью задолго до исчерпания pid_max, так что лимит задач
        # user.slice -- это «спусковой крючок» раньше OOM: fork получает
        # EAGAIN, цепочка рассыпается об ошибку, агент видит stderr вместо
        # висящей VM. 1024: потолок «1024 × 11 МБ» ≈ RAM VM с учётом свопа;
        # обычной работе (сборки, десятки процессов на сессию) хватает с
        # запасом. Службы kandev/dsh-web -- ниже, там свои TasksMax: они в
        # system.slice, этот лимит их потомков не видит.
        services.logind.settings.Login.UserTasksMax = 1024;

        virtualisation.docker = {
          enable = true;
          # Контейнеры получают прокси через ~/.docker/config.json
          # (DOCKER_CONFIG ниже); демон (загрузки) -- через daemon.json.
          daemon.settings = {
            proxies = dockerProxies // lib.optionalAttrs (cfg.registryMirror != null) {
              # Зеркало на мосту -- напрямую, а не через фильтрующий прокси
              # (тот отбросил бы приватный адрес моста).
              no-proxy = "${noProxy},${cfg.registryMirror.host}";
            };
          } // lib.optionalAttrs (cfg.registryMirror != null) {
            insecure-registries = [ cfg.registryMirror.host ];
          };
        };
        networking.hosts = lib.optionalAttrs (cfg.registryMirror != null) {
          ${hostIp} = [ cfg.registryMirror.host ];
        };
        # cliPluginsExtraDirs: `docker compose` / `docker buildx` (синтаксис v2)
        # нужны плагины в пути поиска CLI; пакеты nixpkgs кладут их в
        # libexec/docker/cli-plugins, а DOCKER_CONFIG указывает в сторону от
        # ~/.docker, поэтому каталоги перечислены здесь.
        environment.etc."agent-docker/config.json".text = builtins.toJSON {
          proxies.default = dockerProxies;
          cliPluginsExtraDirs = [
            "${pkgs.docker-compose}/libexec/docker/cli-plugins"
            "${pkgs.docker-buildx}/libexec/docker/cli-plugins"
          ];
        };

        # Пользователь хоста, то же имя/uid/home: см. "Что гость видит на хосте".
        users.users.${cfg.user} = {
          isNormalUser = true;
          uid = cfg.uid;
          home = home;
          extraGroups = [ "docker" "wheel" ];
          shell = pkgs.bashInteractive;
        };
        # Root внутри одноразовой VM -- как раз смысл (агенты ставят вещи);
        # граница VM -- гипервизор, а не sudo.
        security.sudo.wheelNeedsPassword = false;

        # Предки точек монтирования, создаваемые от имени пользователя ДО
        # монтирований (см. ancestorsInHome). После монтирования тома home
        # (RequiresMountsFor), перед каждым монтированием общей папки ниже него.
        systemd.services.agent-mountpoints = {
          description = "agent-vm: create mount-point parents owned by ${cfg.user}";
          wantedBy = [ "local-fs.target" ];
          before = [ "local-fs.target" ]
            ++ map (m: "${utils.escapeSystemdPath m.path}.mount") allMounts;
          unitConfig = {
            DefaultDependencies = false;
            RequiresMountsFor = home;
          };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = pkgs.writeShellScript "agent-mountpoints" (lib.concatMapStrings
              (d: "${pkgs.coreutils}/bin/install -d -o ${cfg.user} -g users ${lib.escapeShellArg d}\n")
              ([ home ] ++ mountParents));
          };
        };

        # Только входящие: ключ хоста, скопированный через общую папку. Без
        # входа по паролю, без входа root.
        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            PermitRootLogin = "no";
          };
          authorizedKeysFiles = [ "/mnt/host-share/authorized_keys" ];
        };

        # Таймзона VM -- опция agentVm.timezone (hosts/common.nix задаёт в ней
        # зону exit-ноды прокси). Меняется вся VM -- она одноразовая и
        # отдельных «местных» программ в ней нет.
        time.timeZone = cfg.timezone;

        # Свой GitHub/ssh у агента (2026-11-13): если в agent-secrets лежит
        # ssh/id_ed25519, git/ssh в VM ходят с НИМ (ключ отдельного аккаунта
        # агента, а не ваш -- ваш агент SSH из Bitwarden в VM не пробрасывается).
        # У VM нет маршрута наружу, только HTTP-прокси, поэтому ssh идёт через
        # CONNECT (socat PROXY); прокси фильтрует адрес как для любого другого
        # соединения. Если провайдер режет 22-й порт -- в remote использовать
        # ssh.github.com:443. accept-new: агент неинтерактивен, а known_hosts
        # лежит на диске VM и при смене ключа хоста ssh всё равно откажет.
        programs.ssh.extraConfig = ''
          Host *
            ProxyCommand ${pkgs.socat}/bin/socat - PROXY:${hostIp}:%h:%p,proxyport=${toString proxyPort}
            IdentityFile ${secretsDir}/ssh/id_ed25519
            IdentitiesOnly yes
            StrictHostKeyChecking accept-new
        '';

        # Обычным бинарникам Linux (среды выполнения mise, пакеты npm с
        # готовыми бинарниками) на NixOS нужен динамический загрузчик: та же
        # причина, что у modules/nixos/nix-ld.nix на хосте.
        programs.nix-ld.enable = true;

        # sessionVariables, а не variables: вторые читают только login-оболочки,
        # а `agent-vm claude` -- это `ssh host 'cd ... && exec claude'`, не-login
        # команда. sessionVariables проходят через pam_env, который sshd
        # применяет к каждой сессии, будь то команда или оболочка.
        environment.sessionVariables = {
          DOCKER_CONFIG = "/etc/agent-docker";
          # Только идентичность git (user.*, блоки includeIf): записывается
          # `agent-vm up` из конфига хоста. Читается как СИСТЕМНЫЙ конфиг, так
          # что собственный `git config --global` пользователя по-прежнему
          # побеждает.
          GIT_CONFIG_SYSTEM = "/mnt/host-share/gitconfig";
          # Установки npm -g (dsh) попадают в постоянный домашний каталог
          # пользователя.
          NPM_CONFIG_PREFIX = npmPrefix;
          # Те же две переменные, что в modules/nixos/notebooklm-tooling.nix.
          PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
          PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
          # Chromium из systemPackages для всего, что не Playwright: puppeteer
          # (иначе качает свой Chrome, который на NixOS не запускается без
          # nix-ld-библиотек), chrome-devtools-mcp, lighthouse (CHROME_PATH).
          CHROME_PATH = "${pkgs.chromium}/bin/chromium";
          PUPPETEER_EXECUTABLE_PATH = "${pkgs.chromium}/bin/chromium";
          PUPPETEER_SKIP_DOWNLOAD = "1";
        } // lib.optionalAttrs cfg.services {
          # Те же клиентские переменные, что задавала бывшая agent-sandbox (agent-services.nix в ветке `agent-sandbox`).
          PGHOST = "127.0.0.1";
          PGUSER = "postgres";
          REDIS_URL = "redis://127.0.0.1:6379/0";
        };

        # Один файл окружения для КАЖДОГО способа запуска процесса в VM:
        # login-оболочки (extraInit), `agent-vm claude/shell` (bin/agent-vm
        # подключает его в команде ssh) и kandev/dsh-web (их ExecStart), чьи
        # потомки -- агенты. PATH, в таком порядке:
        # 1. обёртка claude (packages/claude-code.nix) -- перед всем, что может
        #    содержать другой `claude`: у shims mise он есть (случайный Claude
        #    Code в node у mise хоста), у npm-global -- собственный Claude Code.
        #    Голый `claude` мимо обёртки ищет .claude.json в $HOME, а не в
        #    ~/.claude, и просит войти заново (замечено 2026-11-02 ещё с
        #    аккаунтами). Сама обёртка делает exec бинаря npm-global.
        # 2. shims mise: бинарники `ruby`/`node`/`go`/gem разрешают версию из
        #    .tool-versions/mise.toml текущего каталога. Без них агенты вручную
        #    писали `PATH=~/.local/share/mise/installs/ruby/2.5.1/bin:...`
        #    (2026-11-02). Shims подходят неинтерактивным агентам; `mise activate`
        #    работает только через хук интерактивного приглашения. Инструмент
        #    без закреплённой версии падает на системный.
        # 3. системный путь, затем npm-global (dsh) последним.
        # Те же уроки, что у бывшей песочницы (ветка agent-sandbox,
        # packages/agent-sandbox.nix): доверять монтированиям проектов и
        # worktree'ам kandev (для mise они лежат вне монтирований,
        # ~/.kandev/tasks; агент всё равно может записать mise.toml в любой из
        # них) -- недоверенный mise.toml = инструменты молча отсутствуют; и
        # никакого GOROOT от mise (он ломал любую другую версию Go, которую
        # разрешают shims).
        # Ещё из того же, сверено с песочницей 2026-11-02:
        # - MISE_DATA_DIR -- собственный у гостя (home.img): установки хоста
        #   смонтированы только для чтения в каталоге данных mise ПО УМОЛЧАНИЮ,
        #   так что `mise install` и reshim было некуда писать; теперь они
        #   подключаются через MISE_SHARED_INSTALL_DIRS (проверено: закрепления
        #   3.3.10/2.5.1 работают).
        # - GEM_HOME в домашнем каталоге гостя: gems нельзя класть в Ruby хоста
        #   только для чтения. Завершающий ':' в GEM_PATH добавляет собственные
        #   каталоги gem у Ruby (хоста, только для чтения) -- ищутся после
        #   GEM_HOME. Проверено: `gem install` работает. Его каталог bin идёт в
        #   PATH.
        # - заголовки/библиотеки системных пакетов для нативных gem'ов и
        #   node-gyp (pg, nokogiri, ...): CPATH/LIBRARY_PATH/PKG_CONFIG_PATH
        #   на системный профиль, который линкует /include и pkgconfig с
        #   выводами "dev" (extraOutputsToInstall ниже).
        # - ~/.local/bin (pip --user, готовые бинарники; их запускает nix-ld).
        # - GOFLAGS=-modcacherw: файлы кэша модулей доступны на запись, поэтому
        #   их можно удалять без chmod.
        # - git по ssh: в VM нет ключа; сказать об этом вместо ошибки ssh.
        # Ревью 2026-11-13, два изменения:
        # - GEM_HOME отдельный на каждую версию Ruby (каталог gems/<версия>):
        #   один общий каталог смешивал нативные расширения, собранные под
        #   разные ABI (pg/nokogiri под 2.5.1 грузил Ruby 3.x -> LoadError), а
        #   заглушки в bin перетирали друг друга. Версия берётся у mise для
        #   ТЕКУЩЕГО каталога в момент подключения файла: агенты запускаются
        #   как `cd <проект> && . env.sh && ...`, так что это версия проекта.
        #   Шаблон mise `{{ tools.ruby.version }}` в [env] не подошёл: без
        #   активного Ruby он роняет КАЖДЫЙ вызов mise ("Field `ruby` is not
        #   defined", проверено). Ранее поставленные gems из общего каталога
        #   ~/.local/state/gems нужно один раз поставить заново.
        # - файл идемпотентен: его подключают несколько раз в одном дереве
        #   процессов (extraInit, ssh-префикс agent-vm, kandev, dsh), и PATH с
        #   GOFLAGS росли с каждым проходом. Сторож AGENT_VM_ENV пропускает
        #   повтор; часть про gems выполняется каждый раз (версия Ruby зависит
        #   от каталога), но PATH дополняет только новым путём.
        # - git по ssh: сообщение «недоступно» только когда у агента нет
        #   своего ключа (agent-secrets/ssh/id_ed25519, см. programs.ssh выше);
        #   GH_TOKEN -- токен GitHub-аккаунта агента, если он положен.
        environment.etc."agent-vm/env.sh".text = ''
          export MISE_DATA_DIR=${home}/.local/share/mise-vm
          ${lib.optionalString cfg.miseInstalls "export MISE_SHARED_INSTALL_DIRS=${miseInstalls}"}
          export MISE_TRUSTED_CONFIG_PATHS=${lib.escapeShellArg (lib.concatStringsSep ":" (map (m: m.path) cfg.mounts ++ [ "${home}/.kandev" ]))}
          export MISE_GO_SET_GOROOT=false
          unset GOROOT
          _agent_ruby=$(${pkgs.mise}/bin/mise current ruby 2>/dev/null | head -n1 | cut -d' ' -f1) || true
          export GEM_HOME=${home}/.local/state/gems/''${_agent_ruby:-system}
          export GEM_PATH="$GEM_HOME:"
          unset _agent_ruby
          case ":$PATH:" in *":$GEM_HOME/bin:"*) ;; *) PATH="$GEM_HOME/bin:$PATH" ;; esac
          # Обёртка claude и shims mise должны стоять ВПЕРЕДИ системного пути
          # при каждом подключении файла, а не только при первом (сторож
          # AGENT_VM_ENV ниже). Разбор SENTINEL-1406 (2026-11-24): в сессии
          # агента `which go` вернул nix-go 1.27.3 раньше шима mise, и
          # golangci-lint, собранный на go 1.27.0, падал на «could not import
          # embed». Родительский процесс (kandev/агент) мог пересобрать PATH, а
          # сторож повтор пропускал. Теперь оба каталога вырезаются из PATH и
          # ставятся в голову заново -- повтор ничего не раздувает.
          PATH=$(printf '%s' ":$PATH:" | ${pkgs.gnused}/bin/sed \
            -e 's#:${claudeCode}/bin:#:#g' \
            -e 's#:${home}/.local/share/mise-vm/shims:#:#g' \
            -e 's#^:##' -e 's#:$##')
          PATH="${claudeCode}/bin:${home}/.local/share/mise-vm/shims:$PATH"
          # GOPROXY=off в окружении агента (часть сессий SENTINEL-1406) глушил
          # govulncheck и `go mod download` -- VM ходит наружу через фильтрующий
          # прокси, так что «off» здесь только мешает. Явный иной прокси
          # (корпоративный, GOPROXY=https://...) не трогаем.
          if [ "''${GOPROXY:-}" = off ]; then unset GOPROXY; fi
          if [ -z "''${AGENT_VM_ENV:-}" ]; then
            export AGENT_VM_ENV=1
            PATH="${home}/.local/bin:$PATH:${npmPrefix}/bin"
            # Приватный GitLab (packages/agent-gitlab.nix): токены лежат в
            # agent-secrets/gitlab/*.token. Credential helper через
            # GIT_CONFIG_* -- а не /etc/gitconfig: kandev подменяет
            # GIT_CONFIG_SYSTEM файлом из host-share, так что системный
            # конфиг гостя до git не доходит, а переменные наследуются всеми.
            # Добавляем к чужим записям (счётчик), а не затираем их.
            _n=''${GIT_CONFIG_COUNT:-0}
            export "GIT_CONFIG_KEY_$_n=credential.useHttpPath" "GIT_CONFIG_VALUE_$_n=true"
            export "GIT_CONFIG_KEY_$((_n + 1))=credential.helper" "GIT_CONFIG_VALUE_$((_n + 1))=agent-gitlab"
            export GIT_CONFIG_COUNT=$((_n + 2))
            unset _n
            # Go ходит за приватными модулями сам (meta-запрос go-get=1 требует
            # авторизации; git-хелпер для него недоступен), поэтому: GOPRIVATE --
            # хосты из файлов токенов (мимо прокси и sumdb), GOAUTH=git -- токен
            # берётся тем же credential helper'ом, по полному пути модуля.
            # Без `set --`: файл подключают через `.`, и он затёр бы
            # позиционные параметры вызывающего скрипта.
            _hosts=""
            for _f in ${secretsDir}/gitlab/*.token; do
              [ -r "$_f" ] || continue
              _hosts="$_hosts
$(head -n1 "$_f" | cut -d' ' -f1)"
            done
            if [ -n "$_hosts" ]; then
              # git по ssh в VM отключён (нет ключа), а remote'ы проектов
              # заведены как git@хост:путь: для хостов с токеном подменяем на
              # https, где работает credential helper.
              for _h in $(printf '%s\n' "$_hosts" | sed '/^$/d' | sort -u); do
                _n=$GIT_CONFIG_COUNT
                export "GIT_CONFIG_KEY_$_n=url.https://$_h/.insteadOf" "GIT_CONFIG_VALUE_$_n=git@$_h:"
                export "GIT_CONFIG_KEY_$((_n + 1))=url.https://$_h/.insteadOf" "GIT_CONFIG_VALUE_$((_n + 1))=ssh://git@$_h/"
                export GIT_CONFIG_COUNT=$((_n + 2))
              done
              unset _h _n
              if [ -z "''${GOPRIVATE:-}" ]; then
                GOPRIVATE=$(printf '%s\n' "$_hosts" | sed '/^$/d' | sort -u | paste -sd, -)
                export GOPRIVATE
              fi
              export GOAUTH="''${GOAUTH:-git ${home}}"
            fi
            unset _hosts _f
            export GOFLAGS="-modcacherw''${GOFLAGS:+ $GOFLAGS}"
            export CPATH=/run/current-system/sw/include
            export LIBRARY_PATH=/run/current-system/sw/lib
            export PKG_CONFIG_PATH=/run/current-system/sw/lib/pkgconfig:/run/current-system/sw/share/pkgconfig
          fi
          export PATH
          if [ -r ${secretsDir}/ssh/id_ed25519 ]; then
            unset GIT_SSH_COMMAND
          else
            export GIT_SSH_COMMAND='echo "git over ssh is not available in the agent VM: no agent key in ~/.config/agent-secrets/ssh (fetch/pull/push are done on the host)" >&2; false'
          fi
          if [ -z "''${GH_TOKEN:-}" ] && [ -r ${secretsDir}/gh-token ]; then
            GH_TOKEN=$(cat ${secretsDir}/gh-token) && export GH_TOKEN
          fi
        '';
        environment.extraOutputsToInstall = [ "dev" ];
        environment.pathsToLink = [ "/include" "/lib/pkgconfig" "/share/pkgconfig" ];
        environment.extraInit = ''
          . /etc/agent-vm/env.sh
        '';

        # Shims для сред выполнения хоста, которые приходят только для чтения и
        # уже установленными, поэтому ничто в госте не запускает для них `mise
        # reshim` (бинарникам gem вроде rspec/rails он тоже нужен). При загрузке,
        # перед службами агентов, и каждый час для сред выполнения/gem'ов,
        # добавленных на хосте.
        systemd.services.mise-reshim = {
          wantedBy = [ "multi-user.target" ];
          before = [ "kandev.service" "dsh-web.service" ];
          unitConfig.RequiresMountsFor = [ home ] ++ lib.optional cfg.miseInstalls miseInstalls;
          path = [ pkgs.mise ];
          environment.HOME = home;
          serviceConfig = { Type = "oneshot"; User = cfg.user; };
          # Те же MISE_DATA_DIR/общие установки, что и у всего остального.
          script = ". /etc/agent-vm/env.sh; mise reshim";
        };
        systemd.timers.mise-reshim = {
          wantedBy = [ "timers.target" ];
          timerConfig = { OnBootSec = "1h"; OnUnitActiveSec = "1h"; };
        };

        # ---- Postgres + Redis, подняты с самой загрузки ------------------
        # Обычные контейнеры в Docker самой VM (2026-11-13, просьба: «вытащим
        # из системных, просто контейнерами»), а не службы NixOS: те же образы,
        # что у проектов в docker-compose, версия меняется строкой `image`,
        # рядом с контейнерами агентов (`docker ps`, `docker logs postgres`).
        # Запускает их systemd (oci-containers: юниты docker-postgres /
        # docker-redis, перезапуск при сбое -- образ тянется через прокси,
        # который при загрузке может быть ещё не готов).
        # Только loopback VM; роль `postgres` без пароля, как на хосте в
        # modules/nixos/dev-databases.nix: у VM нет других пользователей, а
        # единственный путь внутрь -- ключ хоста.
        # Данные -- на тех же дисках postgres.img / redis.img, в подкаталогах
        # docker/: uid внутри образов (999) не совпадает с прежними службами
        # NixOS, поэтому старые каталоги (/var/lib/postgresql/16,
        # /var/lib/redis-agent/*.rdb) остаются рядом нетронутыми и САМИ не
        # переносятся -- перенос через pg_dumpall/restore (docs/AGENT-VM.md).
        # Образы закреплены по digest (ревью 2026-11-15): тег `16`/`7` плавающий,
        # и на пустом docker.img VM молча получила бы другой образ. Тег в
        # ссылке оставлен для читаемости, движок берёт именно digest (16.16 и
        # 7.4.12 на 2026-11-15). Обновить: `docker pull postgres:16`, затем
        # `docker image inspect --format '{{index .RepoDigests 0}}' postgres:16`
        # и вписать сюда и в modules/nixos/dev-databases.nix.
        virtualisation.oci-containers = lib.mkIf cfg.services {
          backend = "docker";
          containers.postgres = {
            image = "docker.io/library/postgres:16@sha256:dd2bf3ce2dc83a81674cf7f217fcfd8a5009a4b325dda5b843bfee82a06cff6f";
            environment.POSTGRES_HOST_AUTH_METHOD = "trust";
            volumes = [ "/var/lib/postgresql/docker:/var/lib/postgresql/data" ];
            ports = [ "127.0.0.1:5432:5432" ];
          };
          # AOF + снимок RDB: перезапуск не должен терять очередь.
          containers.redis = {
            image = "docker.io/library/redis:7@sha256:2e3eb11462c4e3759e6972678dd051d150ff54b1e60714b3c33b701260172a90";
            cmd = [ "redis-server" "--appendonly" "yes" "--save" "60" "1" ];
            volumes = [ "/var/lib/redis-agent/docker:/data" ];
            ports = [ "127.0.0.1:6379:6379" ];
          };
        };
        # Диски данных должны быть смонтированы раньше контейнеров, иначе
        # docker создал бы каталоги томов в tmpfs корня.
        systemd.services.docker-postgres.unitConfig.RequiresMountsFor = lib.mkIf cfg.services [ "/var/lib/postgresql" ];
        systemd.services.docker-redis.unitConfig.RequiresMountsFor = lib.mkIf cfg.services [ "/var/lib/redis-agent" ];

        environment.systemPackages = with pkgs; [
          git curl jq ripgrep fd tmux vim gnumake gcc nodejs mise
          # Обёртка над mise (packages/mise-wrapper.nix, ELF): маскирует rc≠0
          # у `mise install/use/upgrade`, когда stderr содержит только ошибки
          # «failed to rebuild runtime symlinks» в RO-каталоге установок
          # ХОСТА (SENTINEL-1406, 2026-11-24; детали -- в шапке пакета).
          # ОБЯЗАТЕЛЬНО ELF, а не скрипт: шимы mise -- симлинки на «mise из
          # PATH», то есть на эту обёртку, а execve СКРИПТА подменяет argv[0]
          # на путь скрипта, теряя имя шима. Баш-обёртка из-за этого
          # 2026-11-25 (дважды за день, обе волны OOM) превратила любой
          # `#!/usr/bin/env python3|node` в бесконечную цепочку mise
          # (шим → обёртка → «mise script.py» → исполнение скрипта → shebang
          # → шим → ...) по ~11 МБ на звено: 1574 процесса, 12 ГБ RAM +
          # своп целиком, load 74, VM «упала». hiPrio: тот же bin/mise, что
          # у пакета выше.
          (lib.hiPrio (callPackage ./packages/mise-wrapper.nix { }))
          # gitleaks: pre-commit проектов (lefthook) без него молча пропускал
          # проверку секретов; poppler-utils -- pdftoppm для чтения PDF
          # (приложенные ТЗ/спеки); gotestsum -- Makefile проектов на Go зовут
          # его из PATH, шим mise его не находил (инструмент не закреплён).
          gitleaks poppler-utils gotestsum
          # gl-token, git-credential-agent-gitlab и обёртка glab: токен
          # приватного GitLab выбирается по пути репозитория сам.
          (callPackage ./packages/agent-gitlab.nix { inherit secretsDir; })
          # Системный Python (папка без пина mise падает сюда) сразу с PyYAML:
          # агенты парсят YAML через `import yaml` (2026-11-12). Python из mise
          # получает его через ~/.default-python-packages (modules/home/mise.nix).
          (python3.withPackages (ps: [ ps.pyyaml ]))
          docker-compose docker-buildx
          # Зависимости сборки для компилируемых mise сред выполнения и
          # нативных gem'ов/аддонов npm (ruby, node-gyp, pg, ...), клиенты для
          # баз данных внутри VM и повседневные инструменты.
          pkg-config openssl zlib readline libyaml libffi libxml2 libxslt
          # postgresql_16/redis здесь -- только клиенты (psql, pg_dump,
          # redis-cli); сами серверы -- контейнеры (oci-containers выше).
          cmake go sqlite postgresql_16 redis
          wget unzip zip file less tree htop lsof bind.dnsutils
          # ТОТ ЖЕ пакет-обёртка, что на хосте (claude, claude-sync, ai):
          # базовые настройки и MCP ведут себя одинаково.
          claudeCode
          (callPackage ./packages/kandev.nix { })
          (callPackage ./packages/dsh-setup.nix { })
          ttyd gh which socat pnpm
          # OpenSpec CLI, как на хосте (desktop-apps.nix): проекты
          # llm-dev-template проверяют им свои спецификации. Без него агенты в VM
          # тянули @fission-ai/openspec через `npx -y` (2026-11-02).
          openspec
          # notebooklm-py: `uv tool install "notebooklm-py[browser]"` (нет в
          # nixpkgs). Playwright использует Chromium из nixpkgs (см.
          # sessionVariables), только headless: `notebooklm login` нужно окно,
          # поэтому он делается на хосте, а файл сессии копируется внутрь
          # (docs/AGENT-VM.md).
          uv playwright-driver.browsers
          # Отдельный Chromium (2026-11-12, по мотивам набора virtua.sh/claude-ssh):
          # Playwright свой браузер находит сам (PLAYWRIGHT_BROWSERS_PATH), а
          # puppeteer, chrome-devtools-mcp, lighthouse и просто `chromium
          # --headless` ищут обычный бинарник -- см. CHROME_PATH/
          # PUPPETEER_EXECUTABLE_PATH в sessionVariables. Окна нет (VM без
          # графики), только --headless.
          chromium
          # Остальное из того же набора, чего в VM не было: Rust (cargo/rustc
          # из nixpkgs работают сразу, без `rustup default`; конкретную версию
          # проекта -- через mise), и CLI-мелочи, которые агенты зовут сами.
          cargo rustc rustfmt clippy
          fzf yq-go bat btop
        ];

        # Терминал в браузере. Три слоя (ревью 2026-11-13):
        # - слушает только loopback гостя; снаружи к нему ведёт nginx с
        #   проверкой Host (services.nginx выше) -- защита от DNS rebinding;
        # - --check-origin: страница другого сайта не откроет к нему websocket
        #   с записью (межсайтовый перехват WebSocket);
        # - --credential (basic auth): 127.0.0.1:<порт> на хосте доступен
        #   любому локальному процессу и контейнеру, а это оболочка в VM.
        #   Пароль создаёт `agent-vm up` в host-share и печатает `agent-vm
        #   urls`; пока файла нет (VM запущена мимо `agent-vm up`), терминал
        #   работает без пароля.
        systemd.services.ttyd = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            User = cfg.user;
            WorkingDirectory = home;
            # OOM 2026-11-25 (причина своп-тома выше) убивал и ttyd, и nginx:
            # «терминал завис» выглядело одинаково, а вмешаться в VM (остановить
            # задачи kandev, посмотреть dmesg) можно было только полным
            # рестартом VM. -500, а не -1000: не «неубиваемый», а «последняя
            # жертва» -- при настоящем исчерпании умрут большие процессы
            # (opencode, kandev), а терминал останется рабочим. ttyd/nginx
            # занимают единицы МБ, цена защиты нулевая. kandev НЕ защищён:
            # он сам перезапускается (Restart=on-failure) и защищать его --
            # значит систематически жертвовать агентами.
            OOMScoreAdjust = -500;
            ExecStart = pkgs.writeShellScript "ttyd-start" ''
              args=()
              cred=/mnt/host-share/ttyd-credential
              if [ -s "$cred" ]; then args+=(--credential "$(${pkgs.coreutils}/bin/cat "$cred")"); fi
              exec ${pkgs.ttyd}/bin/ttyd --writable --check-origin --interface lo \
                --port ${toString forwards.terminal} "''${args[@]}" ${pkgs.bashInteractive}/bin/bash -l
            '';
            Restart = "on-failure";
          };
        };

        # Скилы из плагинов Claude (смонтированы с хоста только для чтения) ->
        # ~/.config/opencode/skills VM: иначе opencode, в том числе запущенный
        # kandev, не видит ни одного скила (packages/opencode-skills-sync.nix).
        # При загрузке, перед kandev; плагины, добавленные на хосте позже,
        # доходят после `agent-vm down && up`.
        systemd.services.opencode-skills-sync = {
          wantedBy = [ "multi-user.target" ];
          before = [ "kandev.service" "dsh-web.service" ];
          unitConfig.RequiresMountsFor = [ home "${claudeDir}/plugins" ];
          environment.HOME = home;
          serviceConfig = {
            Type = "oneshot";
            User = cfg.user;
            ExecStart = "${pkgs.callPackage ./packages/opencode-skills-sync.nix { }}/bin/opencode-skills-sync";
          };
        };

        # nodejs + bash в `path`: kandev запускает Claude через
        # `npx @agentclientprotocol/claude-agent-acp` (и так же проверяет
        # модели); без npx в PATH юнита проверка падала с "Probe failed",
        # моделей 0 (найдено вживую 2026-11-02). npm нужен `sh` для скриптов
        # пакетов, см. dsh-install.
        systemd.services.kandev = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          # + весь системный профиль (/run/current-system/sw/bin, systemd
          # дописывает /bin): агенты, которых запускает kandev, наследуют этот
          # PATH, а PATH юнита не включает environment.systemPackages -- у
          # Claude в задаче не было `make` (2026-11-02), как и gcc/psql/rg/...
          # Перечислен последним, чтобы явные пакеты выше по-прежнему побеждали.
          path = [ pkgs.bash pkgs.nodejs pkgs.git pkgs.docker pkgs.gh claudeCode "/run/current-system/sw" ];
          environment = {
            HOME = home;
            DOCKER_CONFIG = "/etc/agent-docker";
            GIT_CONFIG_SYSTEM = "/mnt/host-share/gitconfig";
            # kandev сам запускает claude: через обёртку (базовые настройки,
            # ~/.claude), как делал автозапуск песочницы
            # (CLAUDE_CODE_EXECUTABLE=$(command -v claude)).
            CLAUDE_CODE_EXECUTABLE = "${claudeCode}/bin/claude";
          };
          serviceConfig = {
            User = cfg.user;
            WorkingDirectory = home;
            # Лимит на ВСЕХ потомков kandev (агенты, шимы, сборки): страховка
            # от форк-штормов, см. services.logind.extraConfig выше. Служба в
            # system.slice, UserTasksMax её не видит.
            TasksMax = 1024;
            # kandev всегда кладёт worktree'ы задач в <KANDEV_HOME_DIR>/tasks и
            # не имеет для этого настройки (apps/backend/internal/worktree/provider.go
            # в kdlbs/kandev: "relocate via KANDEV_HOME_DIR, not a separate
            # knob"), тогда как KANDEV_HOME_DIR ещё и переносит базу данных и
            # master.key -- на хосте это не нужно. Поэтому именно этот каталог
            # МОНТИРУЕТСЯ bind'ом из папки хоста. Не симлинк: kandev 0.97
            # отказывается создавать worktree в каталоге tasks, являющемся
            # симлинком ("unsafe task directory: safety anchor must be a real
            # directory", 2026-11-02 -- защита от перенаправления через симлинк).
            # Через bind-монтирование git записывает пути ~/.kandev/tasks/<...> в
            # файлы .git и .git/worktrees/*; на хосте по тому же пути лежит
            # симлинк (правило tmpfiles выше), поэтому эти пути разрешаются и
            # там.
            # `+`: запускается от root (mount); сам kandev по-прежнему от
            # пользователя.
            ExecStartPre = lib.optional (cfg.kandevTasksDir != null) ("+" + pkgs.writeShellScript "kandev-tasks-mount" ''
              set -eu
              PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.util-linux ]}
              target=${lib.escapeShellArg cfg.kandevTasksDir}
              tasks=${lib.escapeShellArg "${home}/.kandev/tasks"}
              mountpoint -q "$tasks" && exit 0
              install -d -o ${cfg.user} -g users -m 0700 ${lib.escapeShellArg "${home}/.kandev"}
              install -d -o ${cfg.user} -g users "$target"
              # Прежняя схема с симлинком оставила здесь ссылку: заменить её.
              [ -L "$tasks" ] && rm "$tasks"
              if [ -d "$tasks" ] && ! rmdir "$tasks" 2>/dev/null; then
                # Собственный каталог tasks у VM уже содержит worktree'ы: они не
                # переносятся и не скрываются автоматически (у свежей VM их нет).
                echo "kandev-tasks-mount: $tasks is a non-empty directory, worktrees stay there; move them to $target by hand" >&2
                exit 0
              fi
              install -d -o ${cfg.user} -g users "$tasks"
              mount --bind "$target" "$tasks"
            '');
            # Через /etc/agent-vm/env.sh: агенты kandev наследуют его окружение
            # (PATH с обёрткой впереди, shims mise, доверие mise).
            ExecStart = pkgs.writeShellScript "kandev-start" ''
              . /etc/agent-vm/env.sh
              exec ${pkgs.callPackage ./packages/kandev.nix { }}/bin/kandev start --backend-port ${toString forwards.kandev}
            '';
            Restart = "on-failure";
          };
        };

        # dsh и его плагины `core`, один раз, в постоянный домашний каталог.
        # Нужен прокси, поэтому повторяется каждые 30 с, пока оба шага не
        # удадутся; файл-маркер (только при успехе) делает последующие загрузки
        # пустой операцией. Тот же dsh-setup, что в песочнице, так что
        # закреплённая версия и список плагинов (packages/dsh-plugins/core.txt)
        # остаются в одном месте. Другие списки (extra, claude-sdk -- второй
        # задаёт вопрос) остаются ручными: `agent-vm shell dsh-setup extra`.
        # bash в `path`: npm запускает скрипты установки пакетов через `sh`, а
        # в PATH юнита systemd по умолчанию оболочки нет -- без неё установка
        # падала в цикле с "spawn sh ENOENT" (скрипт @google/genai, найдено
        # вживую 2026-11-02, причина `dsh -> 000`). pnpm: dsh ставит им свои
        # плагины ("pnpm was not found", в тот же день).
        systemd.services.dsh-install = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          path = [ pkgs.bash pkgs.nodejs pkgs.pnpm pkgs.git (pkgs.callPackage ./packages/dsh-setup.nix { }) ];
          environment = { HOME = home; NPM_CONFIG_PREFIX = npmPrefix; };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = cfg.user;
            Restart = "on-failure";
            RestartSec = 30;
            ExecStart = pkgs.writeShellScript "dsh-install" ''
              set -eu
              [ -e "${dshCoreMarker}" ] && exit 0
              export PATH="${npmPrefix}/bin:$PATH"
              dsh-setup core
              touch "${dshCoreMarker}"
            '';
          };
        };

        boot.tmp.cleanOnBoot = true;

        # Корень гостя -- tmpfs, значит /var/log/journal лежит в RAM гостя (а
        # через неё -- в RAM хоста), и по умолчанию journald растёт до 10 %
        # размера ФС: 214 МБ за сутки работы (2026-11-12). Журнал VM нужен
        # только для разбора текущей сессии -- 64 МБ хватает.
        services.journald.settings.Journal = {
          SystemMaxUse = "64M";
          RuntimeMaxUse = "64M";
        };

        # Проактивное освобождение файлового кэша гостя, чтобы free page
        # reporting (microvm.balloon выше) мог вернуть его хосту.
        # Зачем вообще: общие папки кэшируются ДВАЖДЫ -- в страничном кэше
        # хоста и снова в гостевом, а ядро гостя заполняет всю свою «свободную»
        # RAM кэшем, который хост не может определить как ненужный
        # (гость: 2.6 ГБ занято, 5.8 ГБ кэша = 8 ГБ удерживается на хосте,
        # 2026-11-02). Альтернативы, пробованные/отвергнутые в тот же день:
        # - virtiofs DAX (гость отображает кэш хоста, без копии): у ядра гостя
        #   есть FUSE_DAX, у апстримного QEMU нет DAX для virtiofs.
        # - DAMON_RECLAIM (освобождение холодных страниц в ядре, сделанное
        #   ровно для этого): проверено вживую, ~1 ГБ из 5.6 ГБ за 6 мин даже с
        #   открытыми водяными знаками; его умолчания к тому же отключают его
        #   при менее чем 20 % свободных, то есть когда кэш уже заполнил гостя.
        # - drop_caches: сбрасывает всё, горячее и холодное.
        # memory.reclaim (проактивное освобождение cgroup v2, интерфейс,
        # которым пользуются освободители в пространстве пользователя вроде
        # senpai от Meta) сначала освобождает самые холодные страницы через LRU;
        # проверено: кэш 5.6 -> 2.6 ГБ за 0.25 с.
        # Оставляет 1 ГиБ файлового кэша под горячий набор. Анонимная память не
        # затрагивается (в госте нет swap). EAGAIN при недоборе -- нормально.
        # NB при измерении: большой RSS у virtiofsd -- это RssShmem -- memfd
        # RAM гостя, который он отображает для virtiofs, ТЕ ЖЕ страницы, что и у
        # qemu, а не его собственная память (RssAnon ~35 МБ). Считайте VM один
        # раз, по RSS qemu.
        # path: у юнитов NixOS в PATH по умолчанию только coreutils/findutils/
        # grep/sed/systemd, awk там нет. Без этой строки сервис с 2026-11-02
        # каждые 5 минут падал со status=127 и кэш не освобождался вообще --
        # VM на хосте снова раздувалась (4.6 ГБ RSS qemu при 1.5 ГБ занятых в
        # госте, 2026-11-12).
        systemd.services.proactive-reclaim = {
          path = [ pkgs.gawk ];
          serviceConfig.Type = "oneshot";
          script = ''
            keep=$((1024 * 1024))   # КиБ
            file=$(awk '/^(Active|Inactive)\(file\):/ { s += $2 } END { print s }' /proc/meminfo)
            if [ "$file" -gt "$keep" ]; then
              echo "$((file - keep))K" > /sys/fs/cgroup/memory.reclaim || true
            fi
          '';
        };
        systemd.timers.proactive-reclaim = {
          wantedBy = [ "timers.target" ];
          timerConfig = { OnBootSec = "5min"; OnUnitActiveSec = "5min"; };
        };

        # «proactive-reclaim» для ДИСКА home: та же идея -- чистить до сбоя, а
        # не после. Кэши сборок в VM растут без предела (go-build -- главный:
        # 8.2 ГБ на 2026-11-25), и home.img заполнялся целиком ДВАЖДЫ
        # (2026-11-13 на 20 ГБ, 2026-11-25 на 30 ГБ): opencode/kandev не могут
        # писать свои SQLite, npm падает на ENOSPC, «спустя время всё
        # зависает». Увеличение диска лечит на время (20 -> 30 ГБ хватило на
        # 12 дней), удаляются только ПЕРЕСОЗДАВАЕМЫЕ кэши: первый порог (85%) --
        # go-build (`rm -rf`, а не `go clean -cache`: чистить должно работать
        # и без установленного go; безопасность задокументирована в
        # docs/AGENT-VM.md «Диск home в VM»), второй (92%) -- кэш npm и модули
        # Go (~/go/pkg/mod: перекачаются через прокси, поэтому -- только когда
        # совсем плохо). Раз в час: агенты заполняют диск за часы, не минуты.
        systemd.services.agent-disk-keepfree = {
          description = "agent-vm: drop rebuildable caches when the home disk approaches ENOSPC";
          unitConfig.RequiresMountsFor = [ home ];
          serviceConfig = { Type = "oneshot"; User = cfg.user; };
          script = ''
            usage=$(df --output=pcent ${home} | tail -n1 | tr -dc '0-9')
            [ -n "$usage" ] || exit 0
            echo "home disk usage: $usage%"
            if [ "$usage" -ge 92 ]; then
              rm -rf ${home}/.cache/go-build ${home}/.npm/_cacache ${home}/go/pkg/mod
            elif [ "$usage" -ge 85 ]; then
              rm -rf ${home}/.cache/go-build
            fi
          '';
        };
        systemd.timers.agent-disk-keepfree = {
          wantedBy = [ "timers.target" ];
          timerConfig = { OnBootSec = "10min"; OnUnitActiveSec = "1h"; };
        };

        # Агенты из npm в постоянный домашний каталог VM (~/.npm-global).
        # БЕЗ автообновления (2026-11-13, решение пользователя: «сам обновлю»;
        # до этого был суточный таймер `npm install -g <пакет>@latest` --
        # неприкреплённый код из npm, включая сторонний плагин с доступом к
        # токену шлюза, обновлялся сам). Теперь:
        # - agent-npm-install: при каждой загрузке ставит только НЕДОСТАЮЩЕЕ
        #   (повтор каждые 30 с, пока прокси недоступен);
        # - agent-npm-update: `<пакет>@latest`, запускается только руками --
        #   `agent-vm update`. Не `npm update -g`: он трогал бы и закреплённый
        #   dsh (его версия -- в dsh-install).
        # Самообновление Claude Code выключено базовыми настройками
        # (DISABLE_AUTOUPDATER, packages/claude-code.nix).
        # - Claude Code: двойник home.activation.claudeCodeNpm хоста
        #   (modules/home/mise.nix). Обёртка `claude` (claude-code.nix)
        #   предпочитает $NPM_CONFIG_PREFIX/bin/claude.
        # - opencode v2 (@opencode/cli; v1 opencode-ai удаляется, иначе оба
        #   пакета делят бинарь `opencode`). Готовый бинарник под linux-x64,
        #   запускается через nix-ld. Конфиг -- ~/.config/opencode (выше).
        systemd.services.agent-npm-install = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          path = [ pkgs.bash pkgs.nodejs ];
          environment = { HOME = home; NPM_CONFIG_PREFIX = npmPrefix; };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = cfg.user;
            Restart = "on-failure";
            RestartSec = 30;
            # set -eu (ревью 2026-11-13): без него неудачный `npm install`
            # не ронял юнит (последняя команда скрипта -- `... || true`), и
            # повтора через 30 с не было: opencode отсутствовал до следующей
            # загрузки.
            ExecStart = pkgs.writeShellScript "agent-npm-install" ("set -eu\n" + lib.concatStrings (lib.mapAttrsToList
              (_: pkg: ''
                [ -d "${npmPrefix}/lib/node_modules/${pkg}" ] || npm install -g ${pkg}
              '')
              npmAgents)
              # Закреплённая версия плагина: ставится, когда установленная
              # отличается (в том числе после смены версии в конфигурации).
              + ''
                have=$(${pkgs.jq}/bin/jq -r .version "${npmPrefix}/lib/node_modules/${litellmPlugin}/package.json" 2>/dev/null || true)
                [ "$have" = ${lib.escapeShellArg litellmPluginVersion} ] || npm install -g ${litellmPlugin}@${lib.escapeShellArg litellmPluginVersion}
              ''
              # Переход opencode v1 -> v2 на уже работающей VM (2026-11-13).
              + ''
                if [ -d "${npmPrefix}/lib/node_modules/opencode-ai" ]; then
                  npm rm -g opencode-ai
                  npm install -g --force @opencode/cli
                fi
              ''
              # Прогрев кэша моделей плагина (~/.cache/opencode-litellm). Плагин
              # отдаёт список из кэша сразу, а шлюз опрашивает в фоне; без кэша
              # первый запуск (проба kandev -- ACP session/new) видит только
              # модели opencode по умолчанию. Холодный `opencode models` кэш
              # записывает (проверено 2026-11-13). Неудача не фатальна: кэш
              # появится и после первой настоящей сессии.
              + ''
                if ! ls ${home}/.cache/opencode-litellm/models-*.json >/dev/null 2>&1; then
                  timeout 120 ${npmPrefix}/bin/opencode models --standalone >/dev/null 2>&1 || true
                fi
              '');
          };
        };
        # Только по требованию (`agent-vm update`), таймера нет.
        systemd.services.agent-npm-update = {
          after = [ "network.target" "agent-npm-install.service" ];
          path = [ pkgs.bash pkgs.nodejs ];
          environment = { HOME = home; NPM_CONFIG_PREFIX = npmPrefix; };
          serviceConfig = {
            Type = "oneshot";
            User = cfg.user;
            ExecStart = "${pkgs.nodejs}/bin/npm install -g ${lib.concatMapStringsSep " " (p: "${p}@latest") (lib.attrValues npmAgents)}";
          };
        };

        systemd.services.dsh-web = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" "dsh-install.service" ];
          # Системный профиль последним, как для kandev: dsh тоже запускает агентов.
          path = [ pkgs.nodejs pkgs.pnpm pkgs.git (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) pkgs.gh claudeCode "/run/current-system/sw" ];
          environment = {
            HOME = home;
            NPM_CONFIG_PREFIX = npmPrefix;
            DOCKER_CONFIG = "/etc/agent-docker";
            GIT_CONFIG_SYSTEM = "/mnt/host-share/gitconfig";
          };
          serviceConfig = {
            User = cfg.user;
            WorkingDirectory = home;
            Restart = "always";
            RestartSec = 10;
            # Форк-штормы: лимит потомков, см. services.logind.extraConfig
            # (dsh запускает node-процессы и агентов, шимы mise среди них).
            TasksMax = 1024;
            # Ждёт dsh-install (плагины читаются при старте), а не падает, пока
            # npm ещё качает; перестаёт ждать через 10 мин, чтобы сломанный
            # плагин не держал веб-интерфейс выключенным.
            ExecStart = pkgs.writeShellScript "dsh-web" ''
              . /etc/agent-vm/env.sh
              for _ in $(seq 120); do [ -e "${dshCoreMarker}" ] && break; sleep 5; done
              until [ -x "${npmPrefix}/bin/dsh" ]; do sleep 5; done
              exec "${npmPrefix}/bin/dsh" web --no-open --port ${toString dshLoopbackPort} --trusted-host 127.0.0.1:${toString forwards.dsh}
            '';
          };
        };
        systemd.services.dsh-web-expose = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:${toString forwards.dsh},fork,reuseaddr TCP:127.0.0.1:${toString dshLoopbackPort}";
            Restart = "always";
            DynamicUser = true;
          };
        };
      };
    };
  } {
    # Отдельный элемент слияния: systemd.services также определён выше.
    systemd.services = lib.mapAttrs'
      (name: port: lib.nameValuePair "agent-vm-fwd-${name}" {
        serviceConfig = {
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd ${guestIp}:${toString (guestPort name port)}";
          DynamicUser = true;
          PrivateTmp = true;
        };
      })
      forwards
    // {
      # Не привязывать VM к switch хоста: запущенная сессия агента не
      # перезапускается `nixos-rebuild switch`; новая конфигурация гостя
      # применяется при следующем `agent-vm down && up`.
      "microvm@agent".overrideStrategy = "asDropin";
      "microvm@agent".requires = [ "agent-vm-ssh-key.service" ];
      "microvm@agent".after = [ "agent-vm-ssh-key.service" "agent-vm-proxy.service" ];
      # Увеличить образы до размера из конфигурации (см. autoResize в госте).
      # `truncate -s '>N'` только увеличивает файл (разреженно, места на диске
      # хоста не занимает), уменьшить не может -- данные не теряются. "+" --
      # от root: образы созданы юнитом microvm.
      "microvm@agent".serviceConfig.ExecStartPre = [
        ("+" + pkgs.writeShellScript "agent-vm-grow-images" ''
          cd /var/lib/microvms/agent || exit 0
          for spec in home.img:${toString cfg.homeDiskMiB} docker.img:${toString cfg.dockerDiskMiB}; do
            img=''${spec%%:*}
            [ -e "$img" ] && ${pkgs.coreutils}/bin/truncate -s ">''${spec#*:}M" "$img"
          done
          exit 0
        '')
      ];
    };
  } (lib.mkIf (cfg.registryMirror != null) (
    let
      rm = cfg.registryMirror;
      registryPort = 5001; # только loopback; снаружи -- nginx ниже
      allowed = lib.concatStringsSep "|" (map (lib.replaceStrings [ "." ] [ "\\." ]) rm.allow);
      pass = ''
        proxy_pass http://127.0.0.1:${toString registryPort};
        proxy_set_header Host $host;
        # Слои большие, а первый pull ждёт, пока реестр дотянет их с Harbor.
        proxy_buffering off;
        proxy_request_buffering off;
        proxy_read_timeout 900s;
        client_max_body_size 0;
        limit_except GET HEAD { deny all; }
      '';
    in
    {
      # Реестр в режиме pull-through (distribution proxy): сам ходит в Harbor
      # от хоста (его сеть/VPN, его доверенный CA) и кэширует слои. Читает
      # только; push в такой реестр не принимается. Учётные данные -- из
      # EnvironmentFile (distribution переопределяет конфиг REGISTRY_*), а не
      # из конфигурации: та попала бы в /nix/store, читаемый всеми.
      services.dockerRegistry = {
        enable = true;
        listenAddress = "127.0.0.1";
        port = registryPort;
        extraConfig.proxy.remoteurl = "https://${rm.host}";
      };
      # Логин берётся из уже существующего `docker login` хоста при КАЖДОМ
      # старте службы (скрипт от root, "+"): отдельного аккаунта и копии пароля
      # нет. Файл -- в /run (tmpfs), 0600, читает его systemd (root). Нет логина --
      # реестр стартует без него и Harbor ответит 401 (видно в журнале).
      # Значение в кавычках, \ и " экранированы: так systemd читает EnvironmentFile.
      systemd.services.docker-registry.serviceConfig = {
        RuntimeDirectory = "agent-vm-registry";
        ExecStartPre = "+" + pkgs.writeShellScript "agent-vm-registry-login" ''
          set -eu
          out=/run/agent-vm-registry/credentials.env
          umask 077
          : > "$out"
          auth=$(${pkgs.jq}/bin/jq -r --arg h ${lib.escapeShellArg rm.host} '.auths[$h].auth // empty' ${lib.escapeShellArg rm.dockerConfig} 2>/dev/null || true)
          [ -n "$auth" ] || { echo "agent-vm-registry: no login for ${rm.host} in ${rm.dockerConfig}" >&2; exit 0; }
          creds=$(printf '%s' "$auth" | ${pkgs.coreutils}/bin/base64 -d)
          esc() { printf '%s' "$1" | ${pkgs.gnused}/bin/sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
          printf 'REGISTRY_PROXY_USERNAME="%s"\nREGISTRY_PROXY_PASSWORD="%s"\n' "$(esc "''${creds%%:*}")" "$(esc "''${creds#*:}")" > "$out"
        '';
        EnvironmentFile = "-/run/agent-vm-registry/credentials.env";
      };

      # Список разрешённых путей -- стена против «VM тянет любой образ
      # реестра хостовыми кредами». Слушает ТОЛЬКО адрес моста; в
      # межсетевом экране открыт только для agentbr (agentvm-in выше).
      services.nginx = {
        enable = true;
        virtualHosts."agent-vm-registry-mirror" = {
          listen = [{ addr = hostIp; port = 80; }];
          locations."= /v2/".extraConfig = pass;
          locations."~ ^/v2/(${allowed})/".extraConfig = pass;
          locations."/".return = "403";
        };
      };
      # Адрес моста при загрузке может появиться позже nginx: перезапускать
      # (тот же приём, что у agent-vm-proxy).
      systemd.services.nginx.serviceConfig = {
        Restart = lib.mkForce "always";
        RestartSec = lib.mkForce 2;
      };
    }
  )) ]);
}
