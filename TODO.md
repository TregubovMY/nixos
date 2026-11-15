# TODO

Только открытое. Сделанное — в `docs/REQUESTS.md` (журнал), почему так — в
`docs/REFERENCE.md` и `system-plan.md`. Рабочая машина `demiurge` установлена и
работает (Throne, RubyMine, agent-vm с kandev и терминалом); пункты про неё,
которые уже работают, отсюда убраны 2026-11-02.

## После ближайшего `nixos-rebuild switch` на demiurge (правки 2026-11-02)

- [ ] Трекер времени: `systemctl --user status aw-server awatcher` активны,
      http://localhost:5600 показывает окна.
- [ ] Лок: `Win+L`, затем с другого TTY `systemctl --user kill -s KILL dms` →
      экран остаётся заблокированным, DMS снова показывает пароль.
- [ ] Claude на хосте: `/status` видит managed settings, playwright MCP работает.
- [ ] agent-vm (`agent-vm down && agent-vm up && agent-vm test`):
      в VM `sudo touch f && sudo chmod 4755 f` и `sudo mknod d b 259 0` в
      смонтированной папке → на хосте `f` принадлежит max без setuid-root,
      `mknod` отказывает; `~/.claude/settings.json` в VM не пишется, логин и
      `claude --continue` работают.
- [ ] agent-vm после `agent-vm down && agent-vm up`: `agent-vm status` даёт
      `dsh -> 200` (в `dsh-install` добавлены `sh` и `pnpm`), `claude-npm-install`
      активен, `claude --version` в VM совпадает с хостом, в kandev у Claude
      видны модели (в PATH kandev добавлены `npx` и `sh`).
- [ ] KDE Connect с телефона в домашней сети по-прежнему находит машину.
- [ ] Выход из сессии и вход обратно после правки `hyprland.nix` (UWSM, отдельный коммит).

## agent-vm

- [ ] Запуск claude в папке, которой нет в `agentVm.mounts` — выбрать
      вариант (предложения — в разговоре 2026-11-02; после выбора — в `docs/AGENT-VM.md`).
- [ ] Смонтировать `.git/hooks` проектов только для чтения поверх rw-шары
      (самый вероятный канал из VM на хост).
- [ ] Тест `bin/agent-vm` с фейковым ssh в flake check `scripts`.
- [ ] По желанию: allowlist доменов в фильтре (sing-box `domain_suffix` + `final = reject`).
- [ ] По желанию: GUI/Playwright с окном в госте.
- [ ] Домен, доступный только через прокси Throne (нужен sniff на его inbound) — проверить из VM.

## Безопасность (остаток ревью 2026-11-02)

- [ ] Контейнеры podman хоста видят loopback хоста (`--map-host-loopback`:
      Postgres без пароля, Redis, порты agent-vm, aw-server). Оставлено
      сознательно — этим пользуются compose-проекты (БД хоста).

## Установка на mimir (ноутбук, ещё не установлен)

- [ ] `bin/install-host mimir /dev/<диск>` с NixOS ISO (`docs/INSTALL.md`);
      `install-host` ещё не запускался (в VM прошёл его предшественник).
      Сначала прогнать в VM: проверить, что `~/.config`/`~/.local` после
      первой загрузки принадлежат max (исправление tmpfiles agent-vm).
- [ ] Закоммитить `hosts/mimir/facter.json`.
- [ ] Secure Boot: Setup Mode → `sudo sbctl enroll-keys --microsoft` →
      включить → `bootctl status` (на demiurge Secure Boot выключен).
- [ ] Throne + VLESS из Bitwarden, затем `desktopApps.rubymine.enable = true`
      в `hosts/mimir/configuration.nix`.
- [ ] Проверить hibernate (swap в LUKS, `resumeDevice`).

## llm-dev-template (`~/code/my/llm-dev-template`)

- [ ] Прогнать одну настоящую задачу через все шаги workflow (kandev в VM).
- [ ] Заново импортировать `.kandev/workflow.yml` в kandev (шаг «Архив»);
      правки не закоммичены в репозитории шаблона.
- [ ] Бэкап локальных спек `--team` (`openspec/` не в git проекта): отдельный
      приватный git или ничего (ADR 0003 шаблона).

## После `make switch` (правки 2026-11-13, подробно — docs/REQUESTS.md)

- [x] Базы VM перенесены в контейнеры (2026-11-15, сделал пользователь).
- [x] `make switch HOST=demiurge`, `agent-vm down && agent-vm up`, `agent-vm test` (2026-11-15: всё ok).
- [x] В VM: `agent-vm claude` → `/login` (2026-11-15).
- [x] opencode в kandev видит скилы (2026-11-15, подтвердил пользователь).
- [x] Удалены `~/.local/share/claude-accounts` и копия репозитория после сбоя (2026-11-15).
- [ ] Глазами, по мере работы: терминал VM в браузере спрашивает пароль, kandev
      открывается; экран входа (второй монитор, курсор); клик по уведомлению;
      docker-compose через rootless-сокет (`echo $DOCKER_HOST` после перелогина);
      `aiov` без аргументов.
- [x] nixpkgs обновлён до 2026-11-13 (d5cc683), disko — до 2026-11-10; правки под
      новую версию: убрана удалённая опция `boot.initrd.systemd.enable`, greeter
      переименован в `dux-greeter`.
- [ ] После обновления nixpkgs: `make switch HOST=demiurge` (долго: ~7 ГБ загрузки и
      локальная сборка части пакетов), перезагрузка, ввод пароля LUKS, вход.
      Если не загрузится — выбрать предыдущее поколение в меню загрузчика.
- [x] `~/.config/nixos-local/` положен в Bitwarden (2026-11-15).

## Ревью 2026-11-15 (подробно — docs/REQUESTS.md, строка от этой даты)

- [x] Песочница Claude и этот репозиторий: `nix flake check --no-build` (точным
      текстом, с локальными настройками и без) разрешён мимо песочницы
      (`modules/nixos/claude-managed.nix`). Ложные изменения в `git status` из
      песочницы остаются — из неё не делать `git add -A` (CLAUDE.md).
- [ ] Проверить после switch и перезапуска Claude: `nix flake check --no-build
      --override-input local path:$HOME/.config/nixos-local` выполняется без
      запроса на выход из песочницы.
- [x] Группа `libvirtd` убрана (root без пароля): virt-manager/virsh спрашивают
      пароль через polkit. Группа `input` оставлена (нужна OSD Caps Lock в DMS;
      даёт любому процессу пользователя чтение клавиатур) — решение не принято.
- [x] Сессии Claude: VM монтирует `~/.claude/projects-vm`, общие только каталоги
      смонтированных проектов (`agent-vm sessions`).
- [x] `nix.settings.fsync-store-paths = true`.
- [x] Версии закреплены: `opencode-plugin-litellm` 1.10.0, образы postgres/redis
      по digest (VM и хост).
- [x] После switch (2026-11-15): `agent-vm test` зелёный, сессии на месте.
- [ ] `virt-manager` спрашивает пароль и подключается (проверить первым запуском).
- [ ] Dev-базы хоста — контейнеры пользователя: после switch
      `systemctl --user start dev-databases`, `docker ps` показывает `dev-postgres`
      и `dev-redis`; восстановить данные `psql -h 127.0.0.1 -U postgres -f
      ~/dev-pg-dump-20261115.sql`; затем удалить дамп и `sudo rm -rf
      /var/lib/dev-postgres /var/lib/dev-redis`.

## Отложено

- Удалённый доступ (`remote-access.nix`): на железе не проверены
  `remote-screen` с другого компьютера по Remmina, приём файла LocalSend, бан
  fail2ban (sshd и fail2ban на demiurge работают).
- Anthropic: отдельный пул для `claude -p`/SDK приостановлен, может вернуться.
