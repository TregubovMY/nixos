# agent-vm как отдельный flake — дизайн (2026-11-12)

Цель: вынести agent-vm (`modules/nixos/agent-vm.nix`, `bin/agent-vm`) в
отдельный flake, который подключается на **любом NixOS-хосте** (уровень 1).
Linux без NixOS (уровень 2) не делаем, но решения выбираем так, чтобы не
закрыть к нему дорогу. macOS/Windows — вне рамок.

Предыдущий дизайн и модель угроз: `2026-10-30-agent-vm-design.md`. Модель
угроз не меняется: гость недоверенный, его единственный выход — фильтрующий
прокси на хосте; LAN, VPN, localhost хоста недостижимы.

## Решения (обсуждение 2026-11-12)

| Тема | Было | Стало |
|---|---|---|
| Где живёт | модуль в этом репозитории | отдельный flake в подкаталоге `agent-vm/` этого репозитория (input `path:./agent-vm`); отдельный репозиторий — потом, когда API устоится |
| Сеть | мост `agentbr` + tap + networkd + iptables (`agentvm-in`, FORWARD DROP) + `socket-proxyd` для портов | user-сеть qemu: `-netdev user,restrict=on,guestfwd=...,hostfwd=...` — гость изолирован самим qemu, единственная дырка `guestfwd` к прокси, ssh и веб-порты через `hostfwd` на 127.0.0.1. Ни моста, ни правил файрвола (вопрос iptables/nftables снимается) |
| Прокси | sing-box, выход только в Throne `127.0.0.1:2080` | тот же sing-box-фильтр (приватные/особые диапазоны отбрасываются, адрес проверяется после resolve), выход настраивается: `proxy.upstream = null` (напрямую с хоста; при Throne в TUN-режиме трафик пойдёт через TUN сам) или URL (`socks5://127.0.0.1:2080`, `http://...`); исключения в приватные сети — `proxy.allow = [{ domain; ip; port; }]` (сейчас — LiteLLM) |
| Запуск | системный `microvm@agent`, polkit для `up`/`down` без sudo | **пользовательский** systemd-юнит (`systemctl --user`), автозапуск с сессией пользователя (`wantedBy = default.target`), опция `autostart`. polkit не нужен. sudo допустим как запасной вариант, если что-то из прототипа не взлетит без root |
| virtiofsd | от root + сжатие uid (`--translate-uid squash-guest`) + `--modcaps=-mknod` | от пользователя (непривилегированный режим): файлы на хосте и так принадлежат пользователю, setuid-root и `mknod` невозможны в принципе — оба слоя защиты становятся не нужны |
| Хранение | корень гостя — tmpfs (RAM), пять образов: `home.img`, `docker.img`, `tmp.img`, `postgres.img`, `redis.img` | **один** разреженный `data.img` под корнем гостя: всё изменяемое (`/home`, `/var` с Docker/Podman/Postgres/Redis/журналом, `/tmp`) на диске, в RAM только процессы и кэш. `/tmp` очищается при загрузке. `discard=unmap` на диске + `fstrim` в госте, чтобы образ на хосте сжимался после удалений |
| Память | balloon + free page reporting + `proactive-reclaim` + лимит журнала | то же (после фикса 2026-11-12); с корнем на диске journald лимит остаётся как защита диска |
| Контейнеры | Docker в госте, `docker-load` из podman хоста | Docker **и** Podman в госте (флаги); `docker-load` берёт образы из podman или docker хоста |
| Postgres/Redis | всегда включены (`services`) | флаг `features.databases` |
| mise | всегда | флаг `features.mise` (рантаймы хоста только для чтения, shims, `env.sh`, GEM_HOME, CPATH) |
| Агенты (claude, opencode, dsh) | claude — отдельный юнит npm-установки; dsh — свой юнит; opencode — нет | единый механизм `agents.npm = [ "@anthropic-ai/claude-code" "opencode-ai" ... ]`: установка в постоянный `~/.npm-global` при первой загрузке, обновление таймером раз в сутки (`npm update -g`) |
| Claude-аккаунты | монтирование `claude-accounts/<акк>`, skills/agents ro, `agent-vm account` | **вся** логика claude-accounts (хост и VM: `claude-use`, `ai`, обёртка, правила путь→аккаунт) уходит в ветку `claude-accounts`. В master — обычный Claude Code с `~/.claude`; в VM монтируется `~/.claude` и задаётся `CLAUDE_CONFIG_DIR=~/.claude` (иначе `~/.claude.json` — отдельный файл, а virtiofs делит только каталоги) |
| kandev, dsh-web | в модуле | остаются в этом репозитории, подключаются через `guest.modules` |
| Таймзона | `exitIdentity.timezone` | опция `timeZone` (по умолчанию как у хоста); здесь подставляется `exitIdentity` |

## Набросок опций

```nix
agentVm = {
  enable = true;
  user = "max";                      # без умолчания; uid берётся из users.users
  autostart = true;
  resources = { vcpu = 4; memoryMiB = 8192; diskMiB = 80 * 1024; };
  mounts = [ { path = "/home/max/code/my"; } { path = "..."; ro = true; } ];
  secretDirs = [ "/home/max/.config/agent-secrets" ];
  proxy = {
    upstream = "socks5://127.0.0.1:2080";   # null = напрямую
    allow = [ { domain = "litellm.api.rnds.pro"; ip = "172.22.201.2/32"; port = 443; } ];
  };
  timeZone = config.exitIdentity.timezone;
  webPorts = { };                    # name -> port, hostfwd на 127.0.0.1
  features = {
    docker = true; podman = true; dockerImages = [ ];
    databases = false; mise = true; browser = true; webTerminal = true;
  };
  agents.npm = [ "@anthropic-ai/claude-code" "opencode-ai" ];
  claude.permissions = { ... };      # managed-settings.json гостя
  guest = { packages = [ ... ]; modules = [ ./kandev.nix ]; };
};
```

## Что проверить прототипом в первую очередь (риски)

1. `restrict=on` + `guestfwd=tcp:10.0.2.100:3128-cmd:...` обслуживает
   **много одновременных** соединений (форма `-dev` с chardev — одно
   соединение, поэтому `cmd:`). Запасной вариант — passt.
2. microvm.nix: runner запускается от пользователя (KVM — группа `kvm`),
   virtiofsd в непривилегированном режиме принимает наши аргументы; корень
   гостя на диске (`volumes` с `mountPoint = "/"`) совместим с ro-store
   overlay.
3. Пропускная способность user-сети на `docker pull` большого образа —
   приемлема ли.
4. `agent-vm test` (проверка сетевой политики изнутри) переписать под новую
   сеть и прогнать: LAN, VPN (172.22.x), `10.0.2.2` (хост в slirp — должен
   быть недоступен при `restrict=on`), localhost хоста, метаданные.

## Порядок работ

1. Ветка `claude-accounts` с текущим состоянием; в master — вычистить
   accounts, перенести логин нужного аккаунта в `~/.claude` (какой — решает
   пользователь; сессии `shared/` перенести туда же).
2. Прототип сети (риски 1–3) отдельной минимальной VM.
3. Каркас `agent-vm/` flake: модуль, CLI, ядро (сеть, прокси, монтирования,
   диск, память, ssh). Хост переключается на него.
4. Флаги: docker/podman, databases, mise, browser, webTerminal, agents.npm.
5. kandev/dsh — в `guest.modules` этого репозитория.
6. Документация: `docs/AGENT-VM.md`, `docs/REFERENCE.md`, README flake'а.
