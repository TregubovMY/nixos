# Агент в VM (agent-vm) — как пользоваться


Реализация и CLI находятся в отдельной репе `~/code/my/agent-vm`.
Makefile подключает её через `AGENT_VM` (по умолчанию этот путь). При
прямом вызове Nix укажи `--override-input agent-vm path:/путь/к/agent-vm`,
если локальные настройки содержат `agentVm`.
Агенты с доступом к коду работают в **одной microVM** со своим ядром и своим
Docker: если её взломают, ломается VM, а не хост и не ваша внутренняя сеть.
Устройство и модель угроз — `docs/superpowers/specs/2026-10-30-agent-vm-design.md`,
решения — `docs/REFERENCE.md` «agent-vm».

(До 2026-11-02 была ещё podman-песочница `agent-sandbox` с группами проектов и
одноразовыми контейнерами `--here`; она убрана из master и живёт в ветке
`agent-sandbox`.)

## Идея

Папки проектов лежат в VM по тем же путям, что на хосте (`~/code/my/app` — тот
же `~/code/my/app`), пользователь в VM — вы (`max`, тот же uid и `$HOME`).
Поэтому команда, запущенная в папке проекта, работает в той же папке в VM, а
сессии Claude общие (он хранит их по рабочему каталогу).

```bash
agent-vm up                        # поднять VM, записать git-идентичность, напечатать адреса
cd ~/code/my/app
agent-vm claude                    # claude в VM, в этой же папке   (то же: ai --vm, aiv)
agent-vm claude --continue         # продолжить сессию (общая с хостом)
agent-vm opencode                  # opencode в VM, в этой папке (то же: ai --opencode --vm, aiov)
agent-vm shell [команда]           # шелл/команда в VM, в этой папке
agent-vm forward 3000 5432         # 127.0.0.1:порт на хосте -> тот же порт в VM (ssh -L); 5432 — Postgres VM
agent-vm docker-load postgres:16   # скопировать образ из podman хоста в Docker VM
agent-vm docker-load postgres      # без тега — все теги; можно маску: 'harbor.x/team/*'
agent-vm docker-load --all         # все образы хоста
agent-vm docker-load               # список agentVm.dockerImages (его же копирует up)
agent-vm test                      # проверка сетевой политики ИЗ VM
agent-vm down | status | urls | mounts | reset
```

## Конфиг

В конфигурации Nix, не в рантайме: общие папки virtiofs входят в командную
строку qemu и фиксируются при старте VM. Сами пути — личные, поэтому лежат в
локальных настройках (`~/.config/nixos-local/default.nix`, README «Локальные
настройки»), а не в `hosts/<хост>/configuration.nix`.

```nix
agentVm = {
  mounts = [
    { path = "/home/max/code/my"; }                 # чтение+запись
    { path = "/home/max/code/shared-lib"; ro = true; }
  ];
  dockerImages = [ "postgres:16-alpine" "harbor.example.com/team/*" ];  # копируются при agent-vm up
};
```
После правки: `make switch HOST=<имя>`, затем `agent-vm down && agent-vm up`.
Папка не из `mounts`: `agent-vm claude` предупредит и запустится в домашней
папке VM.

Для подбора лимита RAM сравнивайте `free -h` и `cat /proc/pressure/memory`
в госте во время обычной пиковой нагрузки. На хосте `systemd-cgtop -b -n 1 -m`
показывает расход QEMU и virtiofsd по отдельности. Меньший лимит гостя не
ограничивает файловый кэш virtiofsd напрямую.

**Память.** VM получает до `agentVm.memoryMiB` (дефолт 8 ГБ; на demiurge — 12 ГБ,
в локальных настройках — после инцидента 2026-11-25: 8 ГБ без свопа не хватало,
ядро гостя убивало systemd --user, dbus, kandev и opencode, «терминал завис,
kandev не открывается», VM перезапускали дважды за день; разбор позже нашёл
первопричину — не нагрузку, а форк-цикл mise: 1574 зависших процесса по ~11 МБ
съели и RAM, и своп, подробности в «Риски» и в шапке
`packages/mise-wrapper.nix`, сама VM здесь ни при чём — RAM со свопом подняты
как страховка). Файлы общих папок
кэшируются дважды, на хосте и в госте, а гость заполняет кэшем всю свободную
RAM, которую хост не может забрать сам. Поэтому balloon с free page reporting
отдаёт хосту освобождённые страницы, а таймер `proactive-reclaim` каждые 5 минут
освобождает в госте самый холодный кэш сверх 1 ГБ (`memory.reclaim`).
С 2026-11-25 у VM есть и **своп** — файл 7.8 ГБ на собственном томе
`swap.img`: пик нагрузки (kandev + несколько opencode) теперь замедляет
работу, а не убивает службы, и выгруженные страницы освобождают RAM qemu
на хосте (своп хоста выгружал бы qemu целиком и тормозил всё). ttyd и nginx
защищены `OOMScoreAdjust=-500` — терминал и доступ к kandev переживают
OOM-шторм, чтобы можно было вмешаться, не перезапуская VM.
Почему не DAX и не DAMON_RECLAIM — в комментарии в `agent-vm.nix`. `/tmp` в VM
лежит на диске (`tmp.img`, очищается при загрузке), а не в RAM; журнал
systemd (корень гостя — tmpfs) ограничен 64 МБ. До 2026-11-12 таймер падал
(`status=127`, в PATH юнита не было `awk`), и VM на хосте росла — если снова
растёт, первым делом `agent-vm shell systemctl status proactive-reclaim`. Сколько VM
реально занимает на хосте, смотреть по RSS процесса qemu. У virtiofsd RSS тоже
большой, но это та же память гостя (`RssShmem` в `/proc/<pid>/status`), не
складывать.

Если в госте много свободной RAM, а QEMU всё ещё занимает несколько ГиБ,
проверьте `/sys/module/page_reporting/parameters/page_reporting_order` и
`/proc/buddyinfo` в госте. При порядке 9 и страницах 4 КиБ гостю для
возврата памяти нужны свободные блоки от 2 МиБ. Меньший порядок можно
испытывать отдельно от лимита RAM, сравнивая расход QEMU на хосте после
одинаковой нагрузки. В `memory.stat` группы QEMU гостевая память на
memfd учитывается в `shmem`, которое входит в `file`.

Замер на demiurge 2026-12-10, ядро гостя 6.18.63, лимит 12 ГиБ. После
выделения, записи и освобождения 768 МиБ в госте `memory.current` группы
QEMU составил 6403 МиБ при порядке 9, 4746 МиБ при порядке 4 и 4241 МиБ
при порядке 2. Замеры шли последовательно в одной VM, поэтому выигрыш
порядка 2 включает эффект предыдущего теста. Рекомендуемый первый
вариант для рабочей нагрузки — порядок 4. Порядок 9 восстановлен после
теста. Затем порядок 4 применён в работающем госте без перезапуска и
закреплён в модуле гостя через `boot.kernelParams`. Для следующих запусков
параметр попадёт в командную строку ядра после развёртывания обновлённой
конфигурации VM. Прямой тест команды balloon не проведён: сокет QMP
недоступен обычному пользователю хоста.

## Что общее с хостом, а что нет

| | в VM |
|---|---|
| Папки проектов | да, по тем же путям; запись в них — **канал на хост** (см. ниже) |
| Сессии Claude | да: общий **только** `~/.claude/projects` (транскрипты и память проектов) — `--continue`/`--resume` видят одни беседы с обеих сторон |
| Сессии opencode | выгрузка после каждой сессии: `agent-vm opencode` по выходу переносит сессии папки в opencode хоста (тот же id, `--continue` подхватит); вручную — `agent-vm opencode-sync [папка]`, `--force` — обновить уже выгруженные. Сессии opencode живут в SQLite VM (`~/.local/share/opencode`), живой общей БД нет: SQLite + две машины с записью = порча файла (подробности — раздел «opencode в VM») |
| Логин Claude, `settings.json`, `.claude.json`, история команд | **нет**: у VM свой `~/.claude` на её диске. Войти в VM один раз: `agent-vm claude`, затем `/login`. Токен хоста в VM не попадает |
| Skills, agents, commands, plugins, `CLAUDE.md` | видны, **только чтение** (монтирование virtiofs `ro`; `CLAUDE.md` — копия, обновляется при `agent-vm up`) — менять на хосте |
| Docker | **нет**: свой демон, образы и тома в VM (`docker.img`, переживают перезапуск). Публичные образы VM качает сама (`docker pull` через прокси). Образы хоста не видны вживую — **копируются**: `agent-vm docker-load` (имена, маски, без тега = все теги, `--all`), а список `agentVm.dockerImages` — при каждом `agent-vm up`. Уже скопированные пропускаются, другой тег того же образа — просто `docker tag`; пересобранный на хосте — копируется заново при следующем `up`/`docker-load`. Приватный реестр: `docker login` в VM не сохранит токен (`DOCKER_CONFIG=/etc/agent-docker` только для чтения) — такие образы через `dockerImages`. Сокет хоста не пробрасывается никогда |
| git | по умолчанию ваши имя, e-mail, `includeIf`-идентичности; **без вашего ssh и gpg** — пушить с хоста. Можно дать агенту **свои** GitHub и ssh-ключ — раздел «Свой GitHub и ssh у агента» |
| Языки (mise) | рантаймы хоста, только чтение (`MISE_SHARED_INSTALL_DIRS`); свои установки и shims VM — в `~/.local/share/mise-vm`. Shims в `PATH` у всех процессов VM (терминалы, `aiv`, агенты kandev/dsh), версия — по `.tool-versions`/`mise.toml` папки, без пина — системная (у ruby системной нет). Гемы — в `~/.local/state/gems/<версия ruby>` VM (отдельно на каждую версию, с 2026-11-13; ранее поставленные в общий каталог нужно поставить заново). Заголовки системных библиотек для нативных гемов — в `CPATH`/`PKG_CONFIG_PATH`. Всё окружение — один файл `/etc/agent-vm/env.sh`. С 2026-11-24: пакет Claude Code и shims переставляются в голову `PATH` при каждом подключении файла (nix-`go` не перебивает шим); `GOPROXY=off` снимается; `mise install/use/upgrade` не считается упавшим из-за починки симлинков в RO-каталоге хоста (`failed to rebuild runtime symlinks`); в VM есть `gitleaks`, `poppler-utils` (`pdftoppm`), `gotestsum`. С 2026-11-25 обёртка mise — ELF (`packages/mise-wrapper.nix`): shims — симлинки на «mise из PATH», то есть на обёртку, а скрипт-обёртка теряла argv[0] (ядро подменяет его при execve скрипта) и любой `#!/usr/bin/env python3|node` превращала в бесконечную цепочку mise по ~11 МБ — дважды за 25.11 убило VM по OOM. Прерванная в VM `mise install` (прокси, таймауты) оставляет маркер `~/.local/state/mise/incomplete-installs/<tool>/<версия>/` — mise прячет такую версию ДАЖЕ из shared-установок хоста, `mise ls --missing` врёт, агенты переустанавливают (ruby в VM mise к тому же собирает из исходников — NixOS-дефолт, медленно). Лечение: `rm -rf ~/.local/state/mise/incomplete-installs` и хвосты `~/.local/share/mise-vm/{installs,downloads}/<tool>/<версия>`; тяжёлые рантаймы ставить на ХОСТЕ — в VM они подхватываются из shared мгновенно (проверено пробником 25.11: каталог, созданный в shared на хосте, виден в VM сразу) |
| Секреты для агентов | **одна папка** `~/.config/agent-secrets`, только чтение, тот же путь (токен шлюза LLM, общий с хостом; ключ ssh и токен GitHub агента, если заданы). Остальные секреты хоста в VM не видны. Корпоративный шлюз LLM (`agentVm.privateAllow` в локальных настройках: имя **и** адрес **и** порт) — единственное исключение из блокировки приватных адресов; нужен рабочий VPN на хосте. Claude Code запрещено читать эту папку правилами `deny` (`claude-code.nix`) — это защита от случайного чтения, не от намеренного: `cat` через скрипт/`sh -c` и сам opencode правила не останавливают. Настоящая изоляция — прокси на хосте, добавляющий заголовок (токена в VM тогда нет); пока не сделано |
| ssh-ключи, ssh-agent, Bitwarden, `~/.ssh` | нет |
| Сеть | только интернет через фильтрующий прокси; LAN, VPN, `podman0`, метаданные — нет |
| Postgres 16, Redis | **свои, внутри VM, обычные контейнеры Docker** (`docker ps`, `docker logs postgres`; с 2026-11-13, до этого — службы NixOS), поднимаются сами при старте (loopback; `PGHOST=127.0.0.1`, `PGUSER=postgres` без пароля, `REDIS_URL=redis://127.0.0.1:6379/0`); данные на своих дисках, переживают `down`/`up`; с хоста — `agent-vm forward 5432 6379`. Отключить: `agentVm.services = false` |
| Права Claude | **шире, чем на хосте**: к правилам хоста добавлены `docker`/`podman` (на хосте спрашивают), `sudo`, полный `systemctl`, `psql`, `redis-cli`, `pg_dump`; `git push`, `reset --hard`, `clean` по-прежнему спрашивают — они бьют по смонтированным папкам; запреты на секреты и массовое удаление те же. Задаётся `/etc/claude-code/managed-settings.json` в госте, правится в `agent-vm.nix` (`vmAllow`) |
| GUI/Playwright с окном | нет (Playwright MCP в VM — только headless) |

### Каталоги с тестовыми кредами проекта (2026-11-24)

Классификатор auto-режима отказывает агенту в чтении каталогов вроде
`app/config/keys` или `bruno-collections`, и агент простаивает. Если каталог уже
внутри смонтированного проекта, достаточно правила в `~/.config/nixos-local`:
`agentVm.autoModeAllow = [ "Reading files under … is allowed: test credentials,
no production secrets" ]` — оно попадает в `autoMode.allow` managed-настроек VM
(`$defaults` сохраняются). В проектный `.claude/settings.json` правило класть
бесполезно: классификатор `autoMode` оттуда не читает, а allow-правила проекта VM
игнорирует (`allowManagedPermissionRulesOnly`). Правило — подсказка
классификатору, не защита; VM видит всё, что лежит в каталоге, поэтому прод-секретов
там быть не должно. Каталог вне монтирований — добавить в `mounts` (при желании
`ro = true`). После правки — `switch` и `agent-vm down && up`.

### Исключить подкаталог из монтирования (2026-11-24)

`agentVm.mounts = [ { path = "…/acme"; exclude = [ "app/config/prod" ]; } ]` —
VM видит этот подкаталог пустым. Стена на хосте: юнит virtiofsd получает
`InaccessiblePaths=` (`modules/nixos/agent-vm.nix`), а не tmpfs в госте — у гостя
sudo, он бы просто размонтировал. Пути только относительные, без `..`; нет
каталога — не ошибка. Действует после `switch` и `agent-vm down && up`. Проверка:
`agent-vm shell ls -la <путь>` — пусто.

### Образы из приватного реестра без учётных данных в VM (2026-11-24)

`agentVm.registryMirror = { host = "<harbor>"; allow = [ "<проект>" ]; }` (в
`~/.config/nixos-local`): VM делает обычный `docker pull <harbor>/<проект>/<образ>:<тег>`,
а тянет его хост — своей сетью/VPN и тем логином, который уже есть на хосте
(`docker login`, `~/.docker/config.json`; отдельный аккаунт не нужен). VM кредов не получает.

- На хосте: `services.dockerRegistry` в режиме pull-through (только 127.0.0.1:5001)
  и nginx на адресе моста `10.200.0.1:80`. nginx пускает только
  `/v2/` и `/v2/<allow>/…`, только GET/HEAD: образы из других проектов того же
  Harbor хостовыми кредами VM не получит.
- Логин: при каждом старте `docker-registry` скрипт от root читает
  `auths["<harbor>"]` из `~/.docker/config.json` хоста и кладёт в root-only файл
  `/run/agent-vm-registry/credentials.env` (в `/nix/store` не попадает). Сменили
  пароль/логин на хосте — `sudo systemctl restart docker-registry`. Права — вашей
  учётки, поэтому сужает только allowlist путей; при желании можно сделать
  отдельный robot-аккаунт и залогиниться им в другой файл (`dockerConfig`).
- В госте: имя реестра → адрес моста (`/etc/hosts`), демон Docker не использует для
  него фильтрующий прокси и считает его `insecure-registries` (простой HTTP,
  мост виден только хосту); порт 443 на мосту закрыт явным отказом, чтобы docker не
  ждал тайм-аут перед откатом на http.
- Побочный эффект: из VM `curl https://<harbor>` не работает (имя смотрит на хост);
  поддерживается только `docker pull`. Образы кэшируются на хосте в
  `/var/lib/docker-registry`.
- Запасной путь для разовых образов — `agentVm.dockerImages` / `docker-load`
  (копия образа из Docker хоста).

## Что агент может запускать в VM сам (2026-11-24)

Памятка по итогам SENTINEL-1406: чтобы агент не докладывал про «блокеры» по
одному, а сразу знал, что где работает.

| Что | Где и как | Условие |
|---|---|---|
| unit-тесты (`make test`, `go test`, `rspec`) | в VM, сразу | версия языка закреплена в `mise.toml`/`.tool-versions` (шим mise), иначе системная |
| `make lint`, `make generate` (Go: golangci-lint, buf, protoc-gen-*) | в VM | инструменты ставит `mise install` (ошибки симлинков в RO-каталоге хоста обёртка `mise` гасит); если `buf` — «No executable found», `mise install --force buf@<версия>` |
| Postgres, Redis | контейнеры VM с загрузки (loopback) | `agentVm.services` |
| docker/compose проекта | Docker самой VM | образы из приватного Harbor — `docker pull` через зеркало (`registryMirror`), без логина в VM |
| системные тесты (Chrome + тестовая ЕСИА) | в VM, headless Chromium | доступ к стенду есть (`curl` → 301); тестовые креды — в смонтированных каталогах проекта (`app/config/keys`, `bruno-collections`), чтение разрешено правилом `autoModeAllow` |
| git fetch/push, CI | `git`, `glab ci status/retry` из VM | файл токена в `~/.config/agent-secrets/gitlab/`; пушить можно в feature-ветки, защищённые ветки — только Maintainer |
| приватные Go-модули | `go mod download` | тот же токен (`GOPRIVATE`/`GOAUTH` выставляет `env.sh`) |
| PDF в текст/картинки | `pdftoppm` | есть в VM |
| pre-commit проектов (lefthook) | в VM | `gitleaks` есть |

Предполётная проверка: `cd <проект> && agent-vm doctor` (или `agent-vm doctor <папка>`)
прогоняет в VM тем же окружением, что у агента, все пункты разом: версии из `mise.toml`,
инструменты из `Makefile`, шим `go`, `GOPROXY`, токен GitLab и `git ls-remote` по каждому
remote, образы из compose, демон Docker, место на диске. Агенту стоит запускать её в
начале задачи вместо того, чтобы натыкаться на блокеры по одному.

Мелочи, на которых агенты теряли время (одна строка в PROCESS шаблона — B-пункты в `TODO.md`):
- хук блокирует `sleep N; tail` — ждать через Monitor/фоновый запуск, а не `sleep`;
- `cd x && grep …` иногда отклоняется правилом `~/.ssh/**` — писать `grep … путь/`;
- `ask_user_question_kandev` падает при первом вызове без схемы — сначала загрузить через ToolSearch;
- заголовок `create_task_kandev` ограничен по длине;
- ветка `master` занята основным каталогом — слияние через `git -C <основной каталог>`.

## Веб-терминал

Терминал VM доступен с хоста по адресу `http://127.0.0.1:7681`.
`agent-vm urls` показывает параметры доступа. Для рабочих сессий
используй SSH или Orca. Данные прежних задач Kandev и их worktree сохранены.

## Риски

**Главный риск монтирований.** VM защищает систему и внутреннюю сеть, но не
файлы смонтированных папок и не то, что потом запускается из них на хосте:
подложенный `.git/hooks/pre-commit`, `.envrc`, `mise.toml`, скрипт в
`package.json`, задача IDE. Перед запуском чего-либо из проекта, в который
агент писал, смотрите `git diff` **и** `git status --ignored`, хуки; для
чужого кода — `ro = true`.

**Форк-штормы (2026-11-25).** Бесконечная цепочка процессов убивает VM
памятью быстрее, чем OOM-killer спасает службы: 1574 зависших процесса
`mise` (по ~11 МБ каждый, все в ожидании потомка) заняли 12 ГБ RAM и своп
целиком, load 74, OOM-убийства каждые 10–40 секунд. Причина была в
bash-обёртке mise как цели шимов (см. таблицу выше и шапку
`packages/mise-wrapper.nix`) — закрыта ELF-обёрткой. Страховка на будущее:
`TasksMax=1024` у user.slice (`services.logind.settings.Login.UserTasksMax`)
и у служб kandev/dsh-web — цепочка упирается в ошибку fork (EAGAIN) и
рассыпается, агент видит stderr вместо зависшей VM. Симптомы на хосте:
`journalctl -u microvm@agent | grep -i "out of memory"` сыплет
убийствами, а `agent-vm shell` не отвечает.

**Настройки и логин Claude хоста VM не видит** (с 2026-11-13). Раньше
`~/.claude` монтировался в VM целиком на запись, и скомпрометированная VM могла
подложить в `settings.json` ключи, которые выполнялись на хосте при следующем
`claude` (`env.BASH_ENV` и т.п. — чистка в `claude-sync` была чёрным списком и
их пропускала). Теперь у VM свой `~/.claude`; с хоста на запись общий только
сессии (транскрипты и память), и то не всех проектов (с 2026-11-15): VM
монтирует отдельный каталог `~/.claude/projects-vm`, куда `agent-vm` переносит
каталоги сессий только смонтированных в VM проектов и worktree'ов kandev (в
`~/.claude/projects` на их месте остаются симлинки; раскладка обновляется при
`agent-vm up/claude/opencode/shell`, руками — `agent-vm sessions`). Сессии и
память остальных проектов хоста VM не видит и изменить не может — раньше она
читала транскрипты всех проектов и могла писать в их память, которую Claude
подгружает в каждую новую сессию сам. Что осталось и чем это грозит: в общих
проектах подделанный транскрипт может направить `claude --continue` на хосте,
поэтому сессии, которые вела VM над чужим кодом, на хосте не продолжать.
Не проверено вживую: что Claude Code на хосте штатно работает с каталогом
проекта-симлинком (`claude --continue` в смонтированном проекте после первого
`agent-vm up`).
На хосте дополнительно: песочница Bash и «только наши хуки и MCP» —
`modules/nixos/claude-managed.nix`.

- Всё, что лежит в VM (её собственный логин Claude, содержимое
  `~/.config/agent-secrets`), при взломе считается украденным: при работе с
  чужим кодом — `/logout` в VM после или отдельная подписка с лимитами; ключ и
  токен агента — с минимальными правами.
- **Сеть**: всё наружу — через `HTTP(S)_PROXY` (docker, git, npm, curl
  настроены); сырой TCP/UDP не работает. Порты контейнеров из VM —
  `agent-vm forward`.
- `nixos-rebuild switch` работающую VM не перезапускает.

## Как запустить claude: `ai`, `aiv`

| Команда | Что делает |
|---|---|
| `ai [аргументы claude]` | на хосте, в этой папке |
| `aiv` (= `ai --vm`) | в VM, в этой папке (папка должна быть в `agentVm.mounts`) |

Аргументы после наших опций уходят в `claude` как есть: `ai --continue`,
`aiv --resume`. Наши опции — только длинные и только в начале. Беседу, начатую
`ai` в папке, продолжит `aiv` там же (`--continue`/`--resume`), и наоборот.

## Claude: конфиг `~/.claude`

Обёртка `claude` задаёт `CLAUDE_CONFIG_DIR=~/.claude` (поэтому и
`.claude.json` лежит внутри, а не в `$HOME`). У хоста и у VM это **разные**
каталоги: общий только `~/.claude/projects` (сессии). Логин в каждом свой —
`/login` внутри claude. Переключатель нескольких аккаунтов (`claude-use`) убран
2026-11-12 и лежит в ветке `claude-accounts`; перенос со старой раскладки
завершён 2026-11-13, скрипт `bin/claude-migrate-accounts` удалён (старое дерево
`~/.local/share/claude-accounts` можно удалить руками, когда `claude
--continue` видит все беседы).

**Не держать две копии одного логина.** Токен обновления у Claude одноразовый:
если один и тот же `.credentials.json` лежит в двух каталогах и обе копии
используются, первое же обновление токена в одной делает вторую недействительной
— «подписка слетела» (так было 2026-11-13: старая сессия продолжала жить в
каталоге `claude-accounts/work`). Лечится `/login`.

## Отдельный flake и Orca

`make check`, `make dry` и `make switch` используют отдельный flake, если он
есть в `~/code/my/agent-vm`. Путь можно переопределить переменной `AGENT_VM`.
На машине без этой копии доступен встроенный модуль на время миграции.
Имя VM и пути её образов сохраняются.

На demiurge Orca Desktop подключена через `desktopApps.orca.enable`.
На другом NixOS-хосте включи ту же опцию в конфигурации десктопа.
В Orca Desktop добавь SSH-host `agent-vm`. Строки для `~/.ssh/config`
печатает `agent-vm ssh-config`. Этот адрес доступен с хоста через частный
мост. CLI и Orca используют один SSH-ключ хоста для входа в VM. Отпечаток
ключа гостя сохраняется после первого подключения, сам ключ гостя
переживает перезапуск на диске home. После сброса этого диска удали старую
запись командой `ssh-keygen -R agent-vm`.

Для восстановления Orca достаточно записать SSH-цель, пути репозиториев
в VM и выбранный CLI агента. Настрой эти параметры в UI один раз.
Полный профиль `~/.config/orca` нужен, если хочешь сохранить локальное
состояние приложения. Копируй его после закрытия Orca в зашифрованный бэкап:
в профиле есть данные сессий и ключи приложения.

Git в госте преобразует SSH-адреса GitHub в HTTPS и использует фильтрующий
прокси VM. Публичный репозиторий доступен без аккаунта. Для приватного
репозитория Orca использует Git и `gh` в той среде, где работает worktree.
Для SSH-worktree проверь `gh auth status --hostname github.com` внутри VM.
Можно использовать отдельный токен GitHub с доступом к нужным репозиториям
или добавить в Orca уже существующий checkout на примонтированном пути.
Последний вариант позволяет работать с локальными refs, а обновление
приватного remote выполнять с хоста.


## Git-конфигурация гостя

В локальной конфигурации NixOS хоста можно задать отдельные настройки Git для VM.

```nix
agentVm.gitConfig = {
  user = {
    name = "Agent Bot";
    email = "agent@example.com";
    useConfigOnly = true;
  };
  pull.ff = "only";
};
```

Укажи имя и email своего бота, пересобери конфигурацию и перезапусти VM.
Проверка из гостя: `git config --show-origin --get user.email`. Это системные
настройки Git. Локальный конфиг проекта и глобальный конфиг пользователя
гостя имеют приоритет. Если опция не задана, используется прежний фильтрованный
конфиг. GitLab helper продолжает работать с обоими вариантами. Значения опции
попадают в Nix store, поэтому она подходит для имени, email и настроек Git.

## Bitwarden Secrets Manager

Для рабочих репозиториев на собственном GitLab используем отдельный токен
проекта с согласованными правами. Источник токена — Bitwarden Secrets Manager:
машинная учётка остаётся на хосте, VM получает только выделенный секрет
через временный каталог службы в `/run`. Ручная раскладка токена по каталогам
хоста для этого сценария не требуется. До настройки доставки VM-04/05
открывай в Orca существующий checkout через SSH-цель и обновляй GitLab refs
с хоста. Настройка адресов GitHub к этому сценарию не относится.

Создай в Secrets Manager проект для этой VM и машинную учётку с правом
`Can read` на проект. Сохрани токен машинной учётки в файле на хосте с
владельцем root и правами `0600`. Конфигурация содержит путь файла и ID
выдаваемых секретов. Значения читает только служба на хосте.

```nix
agentVm.secretsManager = {
  tokenFile = "/etc/agent-vm/bws-token";
  files."gitlab/pilot.token" = {
    id = "00000000-0000-0000-0000-000000000001";
    gitlabPath = "gitlab.example.com team/app";
  };
  # files."litellm-token".id = "<ID выделенного токена шлюза>";
};
```

В Secrets Manager запись GitLab содержит только токен бота. Служба
`agent-vm-secrets.service` добавляет строку с адресом проекта для Git helper.
Прочие записи экспортируются как есть. Гость видит каталог выдачи из `/run`
через read-only virtiofs по пути `/run/agent-vm-secrets`. OpenCode и GitLab
helper используют этот каталог при включённом Secrets Manager. При
настроенном Secrets Manager включи в список все нужные гостю тестовые
секреты. Учётные данные Harbor использует зеркало на хосте. После `make switch`
и успешной выдачи перезапусти работающую VM через `agent-vm down && agent-vm up`,
чтобы подхватить новую точку монтирования.

При холодном старте VM может запуститься с пустым каталогом при ошибке
Secrets Manager. Причина видна через `systemctl status agent-vm-secrets`.
Для ротации обнови значение в Secrets Manager, запусти
`sudo systemctl start agent-vm-secrets.service`, проверь доступ и отзови
старый токен у провайдера. Если загрузка завершается ошибкой, предыдущие
файлы доступны до успешного обновления или перезагрузки хоста.

При выключенной опции VM использует прежнее монтирование локального
`~/.config/agent-secrets`. Код в госте может прочитать выданные ему файлы.

Для разовой команды на хосте можно использовать `bws run --project-id <ID> -- 'my-app'`.
CLI получает машинный токен через `BWS_ACCESS_TOKEN` и передаёт секреты проекта
команде через переменные окружения с именами записей. Если приложению нужны
ровно два файла, можно получить каждую запись по ID через `bws secret get`,
извлечь значение из JSON в приватный каталог на tmpfs и удалить каталог при
завершении команды. Это отдельный способ запуска. Штатная выдача VM держит
файлы в `/run/agent-vm-secrets` и после завершения службы выдачи.

На `demiurge` команда `bw-vm` запускает эту же службу для обновления
секретов вручную. При старте VM служба запускается автоматически. Она
читает путь из `agentVm.secretsManager.tokenFile`. Машинный токен
остаётся на хосте, а настроенные записи доступны в госте без подтверждения
на каждый запрос.

Для разовых команд и буфера обмена см. [Как использовать рабочие секреты
Bitwarden?](DAILY-WORKFLOW.md#как-использовать-рабочие-секреты-bitwarden).

## Свой GitHub и ssh у агента

Для доступа к GitHub от имени агента положите в
`~/.config/agent-secrets/` (папка видна в VM только на чтение):

| Файл | Что это | Что даёт в VM |
|---|---|---|
| `ssh/id_ed25519` (+ `.pub`), `chmod 600` | ключ, добавленный в GitHub-аккаунт **агента** | `git fetch/pull/push` по ssh (через прокси, `ssh` в VM настроен сам) |
| `gh-token` | PAT аккаунта агента | `gh` (`GH_TOKEN`) и git по `https://github.com` |

После изменения — `agent-vm down && agent-vm up`. Свой ключ и свой токен сюда
не класть: всё в этой папке при взломе VM считается украденным. Если провайдер
прокси режет 22-й порт — в remote использовать `ssh.github.com:443`.

### Настройки Claude Code

Claude Code установлен из Nix. На хосте и в VM используются отдельные
каталоги `~/.claude`. Личные настройки, включая модель по умолчанию,
можно редактировать в `settings.json`. Nix управляет системными правилами
в `/etc/claude-code/managed-settings.json`.

### Браузер для агента (Playwright MCP)

На хосте Playwright объявлен в `/etc/claude-code/managed-mcp.json`.
В госте при необходимости зарегистрируй его штатной командой:

```sh
claude mcp add --scope user playwright /etc/claude-code/playwright-mcp
```

Launcher использует Chromium из Nix. В графической сессии хоста виден
браузер, в VM используется headless. На хосте можно принудительно выбрать
headless через `PLAYWRIGHT_MCP_HEADLESS=1`.

В VM есть и обычный `chromium` (только `--headless`): для puppeteer,
chrome-devtools-mcp, lighthouse — они находят его через `CHROME_PATH` /
`PUPPETEER_EXECUTABLE_PATH` и не качают свой Chrome. Там же Rust
(`cargo`/`rustc`/`clippy`/`rustfmt`), `fzf`, `yq`, `bat`, `btop`.

### notebooklm-py в VM

В VM есть `uv` и Chromium для Playwright (те же переменные, что на хосте). Пакет
ставится руками: `uv tool install "notebooklm-py[browser]"`. Прокси домены Google
не режет (блокирует только частные адреса). `notebooklm login` нужен видимый
браузер, а в VM он только headless: войти на хосте (`notebooklm login`) и
скопировать файл сессии (`~/.notebooklm`) в тот же путь в VM. Это токен Google
в недоверенной среде: копировать только для отдельного аккаунта и при необходимости
удалять.

### CLI агентов через npm

Claude Code обновляется вместе с Nix. `make agents-update` на хосте
обновляет OpenCode. В VM `agent-vm update` обновляет OpenCode v2, Codex и Pi
в `~/.npm-global`. При обнаружении старого пакета `opencode-ai` сервис
удаляет его и восстанавливает бинарь v2. Для Pi используется `--ignore-scripts`.

### opencode в VM

`aiov` / `agent-vm opencode`. Конфиг — `/etc/opencode/opencode.json` в госте
(глобальный `~/.config/opencode/opencode.json` — симлинк на него) — копия `~/.config/nixos-local/opencode.json` на момент
сборки (на хосте `~/.config/opencode/opencode.json` ссылается прямо на этот файл; в репозитории его больше нет).
Навыки OpenCode устанавливает `agent-toolkit` через `init . --agent opencode`
или `skills-global --agent opencode` для общего набора.
Правка доходит до VM после `switch` и `agent-vm down && up`.

**Сессии opencode — выгрузка на хост, не общая БД (2026-11-25).** Сессии
opencode хранит в SQLite VM (`~/.local/share/opencode`), а не в файлах
каталога проекта, как Claude, — смонтировать «как у Claude» нельзя, а живая
общая БД через virtiofs означала бы запись в один SQLite с двух машин (на хосте
opencode работает параллельно) — это портит файл. Поэтому по выходу из
`agent-vm opencode` его сессии **выгружаются** на хост: `session list` в VM даёт
сессии проекта (включая worktree'ы kandev — они числятся за тем же
git-проектом), каждая переносится `session export` → `session import` с тем же
id; продолжать на хосте — `opencode --continue` в той же папке. Повторная
выгрузка — no-op («Session already exists»). Вручную — `agent-vm opencode-sync
[папка]`; `--force` — удалить и импортировать заново (нужно, чтобы подтянуть
сообщения, добавленные в VM после выгрузки: import не обновляет уже
импортированное). Сессия удалённого worktree kandev импортируется в каталог
запуска — из него же видна в списке. Выгрузка не делается сама для сессий,
начатых внутри VM (веб-терминал, kandev): после них — `agent-vm opencode-sync
<папка>` (для разбора задач kandev — по каталогу worktree в
`~/.kandev/tasks/…`).

**kandev и opencode из PATH (один раз).** kandev по умолчанию запускает свою
изолированную копию opencode и не видит конфиг шлюза (в выборе моделей только
стандартные). Переключить его на наш opencode v2 (`~/.npm-global/bin/opencode`)
— поле `source` в базе kandev, после `switch` и `agent-vm down && up`
(чтобы в VM уже стоял v2), когда в kandev нет работающих задач:

```bash
agent-vm shell
sudo systemctl stop kandev
cp -a ~/.kandev/data ~/.kandev/data.bak-$(date +%F)       # откат — вернуть каталог
sqlite3 ~/.kandev/data/kandev.db "update settings set value = json_remove(json_set(value, '\$.source', 'native', '\$.revision', json_extract(value,'\$.revision')+1), '\$.selected_version') where key='managed_runtime.opencode.selection';"
sudo systemctl start kandev
```

`selected_version` нужно именно удалить: с `source: native` и этим полем kandev
не стартует (`invalid OpenCode runtime selection: native runtimes cannot have a
managed version override`, проверка в `managedruntime/opencode_selection.go`) —
так и вышло 2026-11-13 с первой версией этой команды. Если kandev всё же не
поднялся — `journalctl -u kandev`, откат: остановить, вернуть
`~/.kandev/data` из `data.bak-*`, запустить.

Плагин моделей (`opencode-plugin-litellm`) в VM ставит `agent-npm-install`
заранее и прогревает его кэш (`~/.cache/opencode-litellm`). Если в kandev
«failed to refresh opencode model» — проверить, что
`~/.npm-global/lib/node_modules/opencode-plugin-litellm` есть, и запустить
`opencode models` один раз руками (пишет кэш), затем обновить модели в kandev.

В самой VM проверьте `opencode models | grep "^litellm/"`. В OpenCode v2.3.0 команда `opencode models litellm` выдаёт ошибку аргумента. Прямой DNS в VM может быть недоступен, проверяйте шлюз через штатный прокси.

Проверка на хосте: `curl -s localhost:38429/api/v1/agents/available | jq '.agents[] | select(.name=="opencode-acp") | .model_config.available_models | length'`
— должно стать больше 12 (модели `litellm/*`). Токен шлюза — из
`~/.config/agent-secrets` (смонтирован только на чтение).

## Диск home в VM

`home.img` — 30 ГБ по умолчанию (`agentVm.homeDiskMiB`; на demiurge — 40 ГБ с
2026-11-25: заполнялся дважды — 2026-11-13 на 20 ГБ и 2026-11-25 на 30 ГБ).
Увеличить — поднять опцию, `switch`, затем `agent-vm down && up`: образ дорастает
на хосте перед стартом, а ext4 гость растягивает при монтировании
(`x-systemd.growfs`). Уменьшить так нельзя (нужен новый образ). Место на диске
хоста занимает только реально записанное. Если место кончилось: `df -h ~` в VM,
безопасно чистятся `npm cache clean --force` и `rm -rf ~/.cache/go-build`.
Оборванный ENOSPC `npm install -g` может оставить ссылки в `~/.npm-global/bin`
переименованными в `.claude-XXXX` / `.opencode-XXXX` — лечится `npm install -g
--force @anthropic-ai/claude-code @opencode/cli`.

С 2026-11-25 чисткой занимается таймер `agent-disk-keepfree` (раз в час): при
заполнении home ≥ 85% он удаляет `~/.cache/go-build` (пересоздаётся сборками;
главный пожиратель — 8.2 ГБ на тот день), при ≥ 92% — ещё кэш npm и модули Go
`~/go/pkg/mod` (перекачаются через прокси). Увеличение диска лечит на время
(20 → 30 ГБ хватило на 12 дней), поэтому пороги срабатывают до ENOSPC, а не
после. Рядом на отдельном томе живёт `swap.img` (своп, данных не содержит;
`agent-vm reset` удаляет и его).

## Перенос баз после перехода на контейнеры (2026-11-13)

Postgres и Redis в VM стали контейнерами; данные прежних служб NixOS лежат на
тех же дисках рядом (`/var/lib/postgresql/16`, `/var/lib/redis-agent/*.rdb`) и
сами не переносятся. Если базы нужны — **до** `agent-vm down` со старой
конфигурацией снять дамп, после `up` залить:

```bash
agent-vm shell pg_dumpall > ~/vm-pg.sql      # пока VM ещё на старой конфигурации
# make switch, agent-vm down && agent-vm up
agent-vm shell psql -f /dev/stdin postgres < ~/vm-pg.sql
```
