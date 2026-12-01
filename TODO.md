# TODO

Только открытое. Сделанное — в `docs/REQUESTS.md` (журнал), почему так — в
`docs/REFERENCE.md` и `system-plan.md`. Рабочая машина `demiurge` установлена и
работает (Throne, RubyMine, agent-vm с терминалом); пункты про неё,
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
- [ ] agent-vm после `agent-vm down && agent-vm up`: терминал и SSH
      доступны, сервисы и пробросы dsh и Kandev отключены, версия
      `claude --version` в VM совпадает с хостом.
- [ ] KDE Connect с телефона в домашней сети по-прежнему находит машину.
- [ ] Выход из сессии и вход обратно после правки `hyprland.nix` (UWSM, отдельный коммит).

## После `make switch` (правки 2026-11-25: форк-шторм mise в VM)

Первопричина обоих OOM 25.11: bash-обёртка mise как цель шимов теряла
argv[0] (ядро подменяет его при execve скрипта), и любой
`#!/usr/bin/env python3|node` превращался в бесконечную цепочку mise —
1574 процесса × ~11 МБ = вся RAM + своп, load 74. Разбор —
docs/AGENT-VM.md «Риски» и шапка `packages/mise-wrapper.nix`. Обёртка
заменена на ELF (argv[0] сохраняется), сверху `TasksMax=1024` у
kandev/dsh-web/user.slice — страховка от подобных штормов на будущее.

- [ ] `sudo make switch HOST=demiurge`, затем `agent-vm up` (VM сейчас
      остановлена; её шимы на диске указывают на /run/current-system/sw/bin/mise
      и станут корректными сами — там теперь ELF).
- [ ] В VM: `file ~/.local/share/mise-vm/shims/python3` → «ELF», не «shell
      script» (цель — /run/current-system/sw/bin/mise, обёртка).
- [ ] В VM: `python3 -V`, `node -v`, `~/.npm-global/bin/dsh --version`
      отвечают мгновенно; скрипт с shebang python3 печатает «ok», а не
      молча висит.
- [ ] Час спустя: `agent-vm shell "pgrep -c -x mise"` не растёт, `free -m`
      без деградации, в `journalctl -u microvm@agent` нет OOM-убийств.

## Разбор сессий SENTINEL-1406 (2026-11-24): агент без помощи человека

Источник — транскрипты `~/.claude/projects-vm/*sentinel-1406*` (UTC). Цепочка
cpgofer: интервью (Opus) 12:46–13:24, реализация 13:35–16:07 (из них 2 ч 03 мин
простоя 13:49–15:52 — ждали человека из-за отказа классификатора), ручное ревью
16:09–16:22, «Готово» (GLM) 16:22–16:43. Часть пунктов — в репозитории шаблона
`~/code/my/llm-dev-template` (из песочницы Claude туда не записать — правки
делать отдельной сессией там).

### VM (этот репозиторий)

- [ ] **A1. Тестовые креды без человека.** Классификатор auto-режима отклонил
      `ls` по `app/config/keys` и `bruno-collections` (13:48 и 16:01); агент
      остановился и ждал. Нужна одна легальная точка: `~/.config/agent-secrets/test/<проект>.env`
      только с тестовыми значениями (не прод) + правило в managed-settings VM
      (`autoMode`/allow — формат сверить с докой Claude Code).
      РЕШЕНО 2026-11-24: не копия, а каталоги кредов проекта (`bruno-collections`,
      `app/config/keys`) монтируются в VM только для чтения (`mounts` с `ro = true`)
      + allow-правило на эти пути. Минус, принятый осознанно: VM видит там всё, что
      лежит в папке, — перед монтированием проверить, что прод-секретов там нет.
      СДЕЛАНО 2026-11-24: опция `agentVm.autoModeAllow` → `autoMode.allow` в
      managed-settings VM (+ `$defaults`). Каталоги и так смонтированы целиком
      (`code/work/rnds`, на запись), отдельное ro-монтирование не нужно; отказывал
      именно классификатор. Правило в `~/.config/nixos-local` уже добавлено (оба
      пути sentinel). В проектный `.claude/settings.json` его положить нельзя:
      `autoMode` оттуда не читается, а allow-правила проекта VM игнорирует
      (`allowManagedPermissionRulesOnly`). Осталось человеку: убедиться, что в
      каталогах нет прод-секретов, обновить копию в Bitwarden, `switch`,
      `agent-vm down && up`. Ro-стена для подпапок внутри rw-монтирования — A5.
- [ ] **A2. Приватный GitLab (`br.rnds.pro`).** Хост достижим (curl: 200/401), нет
      только учётных данных: `go mod` на `observability` («no secure protocol»,
      401) — агент руками собирал zip-прокси и `go.sum`; `git fetch/push/ls-remote`
      нет, CI не видно, ветку вливал человек. Токен группы/проекта (Developer,
      `api`+`read_repository`+`write_repository`; `api` нужен для перезапуска джоб/пайплайнов) → credential helper git (Go ходит через git) и
      `GITLAB_TOKEN` для `glab` из `agent-secrets`; защита — protected branches
      и теги (push только Maintainer). РЕШЕНО 2026-11-24: токен группы `sentinel/eshk`
      по умолчанию + токены проектов там, где группа не подходит; файлы
      `agent-secrets/gitlab/<группа-или-проект>.token` (имя хоста и путь в первой
      строке), credential helper (`credential.useHttpPath=true`, самый длинный префикс пути)
      выбирает токен по пути репозитория; `~/.netrc` не годится — привязан к хосту.
      Создаёт токены человек в GitLab.
      ПРОВЕРЕНО вживую 2026-11-24: `git ls-remote origin` и `glab ci status` из VM работают, `go list -m all` в cpgofer разрешает 174 модуля (`GOAUTH=git`, `GOPRIVATE` выставлены); `go mod download` на приватной зависимости с чистым кэшем — не проверен.
      СДЕЛАНО 2026-11-24 (код): `packages/agent-gitlab.nix`
      (`gl-token`, `git-credential-agent-gitlab`, обёртка `glab`), `GIT_CONFIG_*`,
      `GOPRIVATE`, `GOAUTH=git ~` в `env.sh`; логика выбора проверена на фиктивных
      файлах (проект перебивает группу, граница компонента пути, режим «только
      хост»). Осталось человеку: файл токена, затем `switch`, `agent-vm down && up`,
      проверка из VM: `git ls-remote`, `glab ci status`, `go mod download`. Риск:
      `GOAUTH=git` в Go не проверен на приватном модуле — при провале запасной
      путь `~/.netrc` с широким токеном хоста.
- [ ] **A3. Тулчейн в VM.** `mise install` падает (`~/.local/share/mise` хоста — RO;
      `failed to rebuild runtime symlinks`), `buf` «No executable found»,
      `golangci-lint`/`protoc-gen-*`/`gotestsum` — `(missing)`; `go` из nix
      (1.27.3) стоит раньше шима mise и не совпадает с версией сборки линтера
      (1.27.0); нет `gitleaks` (пропуск проверки секретов в pre-commit), `pdftoppm`
      (poppler) для PDF; govulncheck/`npx openspec` не качались (GOPROXY=off в части
      сессий). Сделать: `mise install` в VM пишет только в `mise-vm`; shims раньше
      nix-`go`; `gitleaks`, `poppler-utils`, `gotestsum` в пакеты VM; GOPROXY не `off`.
      СДЕЛАНО 2026-11-24 (код, вживую не проверено — нужен `switch` + перезапуск VM):
      причина «mise install падает» — не запись в `mise-vm` (там всё ставилось), а
      код возврата ≠ 0 из-за починки симлинков в каталоге хоста (RO) → обёртка
      `mise` в VM гасит ТОЛЬКО эту ошибку; PATH: обёртка claude и shims mise
      переставляются в голову при каждом подключении `env.sh`; `GOPROXY=off`
      снимается; добавлены `gitleaks`, `poppler-utils`, `gotestsum`. Не сделано:
      «buf: No executable found» (лечилось `mise install --force`; смотреть после
      перезапуска, повторится ли).
- [ ] **A4. Docker-образы без кредов.** `crypton:0.10.0` не качался («no basic auth
      credentials»). Уже есть `agentVm.dockerImages`/`docker-load` (копия с хоста).
      Добавить `docker-load --pull` (хост тянет своими кредами, потом копия) и
      маски `harbor/…` в локальные настройки. РЕШЕНО 2026-11-24: вместо этого — зеркало-кэш
      на хосте (pull-through, креды Harbor только на хосте) с allowlist путей
      репозиториев; VM делает обычный `docker pull`, daemon.json указывает на
      зеркало. `docker-load --pull` оставить как запасной путь.
      ПРОВЕРЕНО вживую 2026-11-24: `docker pull sentinel.harbor.rnds.pro/sentinel/crypton:0.10.0` из VM работает через зеркало.
      СДЕЛАНО 2026-11-24: опция `agentVm.registryMirror`
      (`host`, `allow`, `dockerConfig`): на хосте `services.dockerRegistry` в режиме
      pull-through (loopback:5001) + nginx на адресе моста :80 с allowlist путей и
      только GET/HEAD; в госте `/etc/hosts` → адрес моста, `insecure-registries`,
      `no-proxy` у демона; 443 на мосту закрыт явным REJECT. Отдельного аккаунта нет:
      при старте службы логин берётся из `~/.docker/config.json` хоста (там уже есть
      `sentinel.harbor.rnds.pro`) и пишется в root-only файл в /run. В `nixos-local`
      стоит `sentinel.harbor.rnds.pro` / `sentinel/*`. Осталось человеку: `switch`,
      `agent-vm down && up`, проверка `agent-vm shell docker pull
      sentinel.harbor.rnds.pro/sentinel/<образ>:<тег>`. Если логин хоста сменился —
      `systemctl restart docker-registry`. Риски: используются права вашей учётки, а не
      урезанного robot (сужает только allowlist путей); docker откатывается на http
      только после отказа https (поэтому REJECT на 443); имя Harbor в VM смотрит на
      хост, `curl https://…` к нему из VM не работает.
- [ ] **A5. Исключение папок из монтирования.** Опция `agentVm.mounts[].exclude =
      [ "относительный/путь" ]`: подкаталог не виден VM вовсе (не `ro`, а пусто).
      Стена должна быть на хосте (virtiofsd), а не в госте — у гостя sudo,
      tmpfs-перекрытие он снимет. РЕШЕНО 2026-11-24: стена на хосте — `InaccessiblePaths=`/
      `TemporaryFileSystem=` в юните virtiofsd (сначала проверить, что microvm.nix
      даёт дополнить юнит; иначе `BindPaths` на пустой каталог).
      СДЕЛАНО 2026-11-24 (код, вживую не проверено): `agentVm.mounts[].exclude` →
      `InaccessiblePaths=-<путь>` в drop-in `microvm-virtiofsd@agent` (microvm.nix
      даёт `overrideStrategy = asDropin`, юнит один на все папки VM). Проверить
      после `switch` + `agent-vm down && up`: `agent-vm shell ls -la <исключённый путь>`
      пусто, и что остальные папки работают. Если virtiofsd не видит подмену
      (свой sandbox) — запасной вариант `BindPaths` на пустой каталог.
- [ ] **A6. Предполётная проверка.** `agent-vm doctor <папка>`: по `mise.toml`/
      `Makefile`/`compose` показать разом, чего нет (инструменты, креды, образы,
      доступ к GitLab/Harbor/ЕСИА), чтобы агент не докладывал про блокеры по одному.
      СДЕЛАНО 2026-11-24 (код; скрипт прогнан на хосте, из VM не проверен): `agent-vm doctor [папка]` —
      инструменты mise (`mise ls --missing`), инструменты из Makefile, шим go, GOPROXY,
      токен и `git ls-remote` по каждому remote, образы compose, демон Docker, место
      на диске. Печатает всё сразу, код возврата ≠ 0 при FAIL.
- [ ] **A7. Автотесты «сразу».** Следствие A1+A3: `make test` (unit) в cpgofer шёл
      сразу, не шли `make lint`/`generate` (A3) и системные тесты (Chrome + тестовая
      ЕСИА: доступ есть — curl 301, нужны креды A1). Описать в `docs/AGENT-VM.md`,
      какие тесты где запускаются.
      СДЕЛАНО 2026-11-24: таблица «Что агент может запускать в VM сам» в `docs/AGENT-VM.md`; в шаблон (PROCESS) — через B-пункты.
- [ ] **A8. Мелочи, найденные в сессиях:** хук блокирует `sleep N; tail` (в PROCESS —
      «ждать через Monitor»); ложный отказ `grep` после `cd` («deny rule ~/.ssh/**»
      — писать `grep path/`, не `cd x && grep`); первый вызов `ask_user_question_kandev`
      падает без схемы (загрузить через ToolSearch заранее); `create_task_kandev` —
      заголовок ≤ лимита; `master` занят основным каталогом — слияние через `git -C`.
      СДЕЛАНО 2026-11-24 в `docs/AGENT-VM.md`; в PROCESS шаблона добавить одной строкой каждое — отдельной сессией в llm-dev-template.

### Шаблон (`llm-dev-template`)

- [ ] **B1. Ревью не сработало как задумано.** Quick/Bugfix: у шага «Ревью» нет
      `prompt` и `auto_start_agent` — человек написал «запускай ревю кода» в
      свободной сессии; в `cpgofer` нет `CLAUDE.local.md` и `scripts/checks`
      (`.agents/` скопировали руками из esia-broker, онбординга не было), поэтому
      `PROCESS.md` в сессию не попал: агент вызвал плагинный `engineering:code-review`
      (не `code-reviewer`-субагента), не писал `ai-review.md`, не гонял checks,
      не коммитил («а закомитить?»). Исправить: (1) промпт `[AI-REVIEW]` и автозапуск
      на «Ревью» во всех потоках; (2) `init.sh` и `--update` проверяют наличие
      `CLAUDE.local.md`/`scripts/checks`, иначе громко «проект не онбордён»; (3) в
      PROCESS: «ревью только по `flows/review.md`, плагинные code-review не
      использовать»; (4) каждый промпт шага начинается с «Read .agents/PROCESS.md».
- [ ] **B2. Параллельные сессии в одной worktree.** Сессия реализации ещё жила, когда
      человек открыл ручное ревью: она увидела 13 чужих изменённых файлов и была
      прервана. В PROCESS: «чужие незакоммиченные изменения — стоп и сообщить, не
      править»; правки ревью — в сессии ревью, не в сессии реализации.
- [ ] **B3. Отчёт родителю дважды.** Первый (16:22:41) отправило ревью-сессия перед
      `step_complete`, не прочитав `evidence/live-check.md`, и написало «живьём не
      проверено»; второй (16:43:27) — «Готово» (GLM), с поправкой. Причина:
      `subtasks.md` и промпт подзадачи говорят «при Готово», а ревью-сессия
      PROCESS не видела. Исправить: отчёт шлёт только шаг «Готово», строит его из
      файлов (`plan.md`, `evidence/`, `git log`), не из памяти; метка
      `.reports/<KEY>/parent-report.sent` против повтора.
- [ ] **B4. «Готово» ≈ 21 мин на GLM (16:22:49→16:43:27).** По родительскому
      сообщению видно, что шаг сделал не «механику»: влил `origin/master` в ветку,
      повторил `make lint`/`make test`, сверил отчёт, слил ветку в `develop`.
      Часть времени обоснована (тесты после слияния), часть — нет (повторная
      проверка отчёта, ожидание вопросов). Журнал GLM-сессии выгружается на хост
      с 2026-11-25 (`agent-vm opencode-sync <папка worktree>`; раньше
      `opencode.db` был только внутри VM): разобрать по ходам. Сделать: `scripts/finish <KEY>` — детерминированно
      (run-metrics, checks, слияние) без LLM; LLM остаётся для ретро и вопросов;
      метки времени подшагов в `run-metrics`.
- [ ] **B5. Спека по умолчанию на Sonnet.** `setup.yml`: Спека/Интервью/Диагностика —
      `claude-wait` вместо `opus-wait`; профиль `Opus` оставить для ручного выбора
      (интервью cpgofer на Opus: 38 мин, 12,8 М токенов кэша, 73 тыс. вывода).
- [ ] **B6. E2E → «Проверка в работе».** Сейчас шаг опциональный и для задач без UI
      пишет «не применимо». Сделать общим: UI — Playwright MCP по DOM/accessibility-
      снимку (текст; GLM не видит картинки), консоль и сеть; API/CLI — поднять
      локальный стенд и прогнать живые запросы (в 1406 это сделал «слайс 9» и нашёл
      расхождения; в cpgofer есть навык `verify`). Запускать после «Реализации»
      автоматически, если план не говорит `verify: none`; скриншоты — только
      Claude и по запросу.
- [ ] **B7. kandev или обычный Claude Code.** Анализ — в ответе 2026-11-24; по
      итогам решить: простые одно-репозиторные задачи — без досок.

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

## Расширение контейнерных сценариев agent-vm

- [ ] После пилота с Docker и зеркалом на хосте проверить rootless Docker и совместимость Podman на том же Compose-проекте. Проверить Docker API и Testcontainers, если проект их использует, а также сеть, права на примонтированные папки и сохранность томов. Решить по результатам, нужен ли второй runtime.
