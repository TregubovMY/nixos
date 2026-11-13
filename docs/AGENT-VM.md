# Агент в VM (agent-vm) — как пользоваться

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

В конфиге хоста (`hosts/<хост>/configuration.nix`, пример — `demiurge`), не в
`~/.config`: общие папки virtiofs входят в командную строку qemu и фиксируются
при старте VM.

```nix
agentVm = {
  mounts = [
    { path = "/home/max/code/my"; }                 # чтение+запись
    { path = "/home/max/code/shared-lib"; ro = true; }
  ];
  dockerImages = [ "postgres:16-alpine" "harbor.example.com/team/*" ];  # копируются при agent-vm up
};
```
После правки: `nixos-rebuild switch`, затем `agent-vm down && agent-vm up`.
Папка не из `mounts`: `agent-vm claude` предупредит и запустится в домашней
папке VM.

**Память.** VM получает до `agentVm.memoryMiB` (8 ГБ). Файлы общих папок
кэшируются дважды, на хосте и в госте, а гость заполняет кэшем всю свободную
RAM, которую хост не может забрать сам. Поэтому balloon с free page reporting
отдаёт хосту освобождённые страницы, а таймер `proactive-reclaim` каждые 5 минут
освобождает в госте самый холодный кэш сверх 1 ГБ (`memory.reclaim`).
Почему не DAX и не DAMON_RECLAIM — в комментарии в `agent-vm.nix`. `/tmp` в VM
лежит на диске (`tmp.img`, очищается при загрузке), а не в RAM; журнал
systemd (корень гостя — tmpfs) ограничен 64 МБ. До 2026-11-12 таймер падал
(`status=127`, в PATH юнита не было `awk`), и VM на хосте росла — если снова
растёт, первым делом `agent-vm shell systemctl status proactive-reclaim`. Сколько VM
реально занимает на хосте, смотреть по RSS процесса qemu. У virtiofsd RSS тоже
большой, но это та же память гостя (`RssShmem` в `/proc/<pid>/status`), не
складывать.

## Что общее с хостом, а что нет

| | в VM |
|---|---|
| Папки проектов | да, по тем же путям; запись в них — **канал на хост** (см. ниже) |
| Сессии Claude, история, логин | да: `~/.claude` смонтирован целиком (токен входа виден в VM) |
| Skills, agents, commands, plugins, `~/.claude/settings.json`/`CLAUDE.md` | видны, **только чтение** — менять на хосте (см. «Настройки Claude») |
| Docker | **нет**: свой демон, образы и тома в VM (`docker.img`, переживают перезапуск). Публичные образы VM качает сама (`docker pull` через прокси). Образы хоста не видны вживую — **копируются**: `agent-vm docker-load` (имена, маски, без тега = все теги, `--all`), а список `agentVm.dockerImages` — при каждом `agent-vm up`. Уже скопированные пропускаются, другой тег того же образа — просто `docker tag`; пересобранный на хосте — копируется заново при следующем `up`/`docker-load`. Приватный реестр: `docker login` в VM не сохранит токен (`DOCKER_CONFIG=/etc/agent-docker` только для чтения) — такие образы через `dockerImages`. Сокет хоста не пробрасывается никогда |
| git | имя, e-mail, `includeIf`-идентичности; **без ssh, без credential helper, без gpg**. Пушить с хоста или по https-токену на один репозиторий (как — README llm-dev-template, «Push из VM без ssh») |
| Языки (mise) | рантаймы хоста, только чтение (`MISE_SHARED_INSTALL_DIRS`); свои установки и shims VM — в `~/.local/share/mise-vm`. Shims в `PATH` у всех процессов VM (терминалы, `aiv`, агенты kandev/dsh), версия — по `.tool-versions`/`mise.toml` папки, без пина — системная (у ruby системной нет). Гемы — в `~/.local/state/gems` VM. Заголовки системных библиотек для нативных гемов — в `CPATH`/`PKG_CONFIG_PATH`. Всё окружение — один файл `/etc/agent-vm/env.sh` |
| Секреты для агентов | **одна папка** `~/.config/agent-secrets`, только чтение, тот же путь (сейчас там токен LiteLLM, общий с хостом). Остальные секреты хоста в VM не видны. Корпоративный шлюз `litellm.api.rnds.pro` (`172.22.201.2:443`) — единственное исключение из блокировки приватных адресов; нужен рабочий VPN на хосте Claude Code запрещено читать эту папку правилами `deny` (`claude-code.nix`) — это защита от случайного чтения, не от намеренного: `cat` через скрипт/`sh -c` и сам opencode правила не останавливают. Настоящая изоляция — прокси на хосте, добавляющий заголовок (токена в VM тогда нет); пока не сделано |
| ssh-ключи, ssh-agent, Bitwarden, `~/.ssh` | нет |
| Сеть | только интернет через фильтрующий прокси; LAN, VPN, `podman0`, метаданные — нет |
| Postgres 16, Redis | **свои, внутри VM, поднимаются сами при старте** (loopback; `PGHOST=127.0.0.1`, `PGUSER=postgres` без пароля, `REDIS_URL=redis://127.0.0.1:6379/0`); данные на своих дисках, переживают `down`/`up`; с хоста — `agent-vm forward 5432 6379`. Отключить: `agentVm.services = false` |
| Права Claude | **шире, чем на хосте**: к правилам хоста добавлены `docker`/`podman` (на хосте спрашивают), `sudo`, полный `systemctl`, `psql`, `redis-cli`, `pg_dump`; `git push`, `reset --hard`, `clean` по-прежнему спрашивают — они бьют по смонтированным папкам; запреты на секреты и массовое удаление те же. Задаётся `/etc/claude-code/managed-settings.json` в госте, правится в `agent-vm.nix` (`vmAllow`) |
| GUI/Playwright с окном | нет (Playwright MCP в VM — только headless) |

## Доски и терминал в браузере

- `http://127.0.0.1:38429` — kandev, `http://127.0.0.1:3080` — `dsh web`,
  `http://127.0.0.1:7681` — терминал (ttyd). Один kandev на все проекты;
  Открывать в отдельном
  профиле браузера: контент из VM недоверенный.
- **dsh** ставится сам при старте VM (`npm -g` в `~/.npm-global` VM, версия
  `0.2.0-rc.2`), `dsh web` слушает 3081 и открыт на 3080 через socat (на
  не-loopback он сам отказывается). Плагины списка `core` ставятся сами
  (`dsh-setup`, повтор каждые 30 с, затем метка `~/.npm-global/.dsh-plugins-core`).
  Остальные списки — вручную: `agent-vm shell dsh-setup extra` (`claude-sdk`
  задаёт вопрос).

### Worktree'ы kandev на хосте

kandev кладёт worktree'ы задач в `<KANDEV_HOME_DIR>/tasks`, отдельной настройки
для этого нет (в исходниках: «relocate via KANDEV_HOME_DIR, not a separate
knob»), а перенос всего `KANDEV_HOME_DIR` утащил бы на хост БД и `master.key`.
Поэтому `agentVm.kandevTasksDir` (у `demiurge` — `/home/max/code/work/rnds/.worktrees`,
внутри rw-монтирования; иначе `nixos-rebuild` откажется) — в VM эта папка
bind-монтируется на `~/.kandev/tasks`, а на хосте `~/.kandev/tasks` — симлинк на
неё же. Симлинк в VM kandev 0.97 не принимает («safety anchor must be a real
directory»). Git записывает пути `~/.kandev/tasks/...`, и на хосте они
разрешаются через симлинк, поэтому worktree не `prunable`, ветка берётся
обычным `git switch`, IDE видит файлы (в том числе незакоммиченные).

Нюанс: пока worktree открыт в kandev, одну ветку не править с хоста параллельно
с агентом (`git switch --ignore-other-worktrees` обходит запрет, но две копии
одной ветки разъедутся).

## Риски

**Главный риск монтирований.** VM защищает систему и внутреннюю сеть, но не
файлы смонтированных папок и не то, что потом запускается из них на хосте:
подложенный `.git/hooks/pre-commit`, `.envrc`, `mise.toml`, скрипт в
`package.json`, задача IDE. Перед запуском чего-либо из проекта, в который
агент писал, смотрите `git diff` **и** `git status --ignored`, хуки; для
чужого кода — `ro = true`.

**Настройки Claude: меняются только на хосте** (ревью 2026-11-02). `~/.claude`
смонтирован в VM (иначе нет общих сессий и логина), но всё, что хостовый
`claude` **загружает** как настройки, инструкции или код, в VM только на
чтение: `settings.json`, `CLAUDE.md`, `{skills,agents,commands,plugins}`. Плагины, навыки, `/model` по
умолчанию — менять на хосте. Свои настройки у VM — отдельный файл в git (блок
`managed-settings.json` в `modules/nixos/agent-vm.nix`). Остаются записываемыми:
логины (`.credentials.json` — обновление токена должно сохраняться),
`.claude.json` (собственное состояние claude-code) и сессии (`projects/`,
`history.jsonl`; подделанный транскрипт может направить `claude --continue` —
для чужого кода не продолжать сессии VM на хосте). Root в VM может снять
ro-монтирование, поэтому на хосте есть страховка: `modules/nixos/claude-managed.nix`
(только наши хуки и MCP) и `claude-sync`, который вычищает из
`settings.json` ключи, запускающие команды.

- Всё, что лежит в VM (включая логин Claude из `~/.claude/.credentials.json`),
  при взломе считается украденным: при работе с чужим кодом — `/logout` после
  или отдельная подписка с лимитами.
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

## Claude: один конфиг `~/.claude`

Хост и VM используют один `~/.claude` (обёртка `claude` задаёт
`CLAUDE_CONFIG_DIR=~/.claude`, поэтому и `.claude.json` лежит внутри, а не в
`$HOME` — VM делит с хостом каталоги, не отдельные файлы). Сменить аккаунт —
`/login` внутри claude. Переключатель нескольких аккаунтов (`claude-use`,
правила папка → аккаунт) убран 2026-11-12 и лежит в ветке `claude-accounts`.

### Переход с claude-accounts (один раз, 2026-11-12)

Закройте все `claude` и VM, затем перенесите аккаунт `work` и общие сессии. **Перенос — до первого запуска `claude` после `switch`**: иначе новая обёртка читает старый `~/.claude` с протухшим логином, и подписка «слетает» на хосте и в VM (так и случилось 2026-11-13; лечится тем же переносом):

```bash
agent-vm down
bin/claude-migrate-accounts work --yes   # копия; старое дерево остаётся для отката
sudo nixos-rebuild switch --flake .#demiurge
agent-vm up
```

Скрипт в конце печатает команду удаления старого дерева — выполнить, когда
`claude --continue` видит старые беседы и не просит логин.

### Общие настройки

Один блок в `modules/nixos/packages/claude-code.nix` (`baseSettings`) —
перед каждым запуском `claude` обёртка вливает его в `~/.claude/settings.json`
(`claude-sync`, на хосте; в VM файл только для чтения). Ключи блока
**перебивают** ручные правки, остальные ключи остаются. Сейчас: без
`Co-Authored-By`/подписи в PR и без ссылки на сессию (`attribution`), модель
`claude-sonnet-5-5`, режим разрешений `auto`, экономия токенов (автосжатие на
500K; без синхронизации скиллов и коннекторов claude.ai, без Artifact, редкие
скиллы выключены). Поменять — править блок и `nixos-rebuild switch`. Уже
запущенный `claude` настройки не перечитывает — перезапустить.

### Браузер для агента (Playwright MCP)

`claude-sync` прописывает MCP-сервер `playwright` в `~/.claude/.claude.json`
(`baseMcp` в `claude-code.nix`); остальные серверы не трогаются, но
на хосте запускаются только разрешённые (`claude-managed.nix`). Браузер —
Chromium из nixpkgs. На хосте в сессии Hyprland окно видно;
`PLAYWRIGHT_MCP_HEADLESS=1` оставляет headless. В VM — только headless.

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

### Claude Code через npm (самообновление)

Nix-пакет `claude-code` неизменяем. Активация home-manager (`claudeCodeNpm` в
`modules/home/mise.nix`) ставит Claude Code в `~/.npm-global`, если его там нет;
дальше он обновляется сам (канал `latest`). Обёртка `claude` запускает
`~/.npm-global/bin/claude`, если он есть, иначе nix-бинарь — базовые
настройки применяются в обоих случаях. В VM — свой `~/.npm-global`: туда
Claude Code и opencode (`opencode-ai`) ставит сервис `agent-npm-install` при
старте VM, а таймер `agent-npm-update` раз в сутки обновляет их до `@latest`
(dsh не трогает — у него закреплённая версия). Список — `npmAgents` в
`agent-vm.nix`. Откат: `npm install -g @anthropic-ai/claude-code@<версия>`
(или `opencode-ai@<версия>`).

### opencode в VM

`aiov` / `agent-vm opencode`. Конфиг — `/etc/opencode/opencode.json` в госте
(глобальный `~/.config/opencode/opencode.json` — симлинк на него) — копия `modules/home/opencode/opencode.json` на момент
сборки (на хосте `~/.config/opencode/opencode.json` ссылается прямо на этот файл).
Правка доходит до VM после `switch` и `agent-vm down && up`.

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

Проверка на хосте: `curl -s localhost:38429/api/v1/agents/available | jq '.agents[] | select(.name=="opencode-acp") | .model_config.available_models | length'`
— должно стать больше 12 (модели `litellm/*`). Токен шлюза — из
`~/.config/agent-secrets` (смонтирован только на чтение).

## Диск home в VM

`home.img` — 30 ГБ (`agentVm.homeDiskMiB`, было 20; заполнился 2026-11-13:
кэши npm/npx, go-build, mise). Увеличить — поднять опцию, `switch`, затем
`agent-vm down && up`: образ дорастает на хосте перед стартом, а ext4 гость
растягивает при монтировании (`x-systemd.growfs`). Уменьшить так нельзя (нужен
новый образ). Место на диске хоста занимает только реально записанное. Если
место кончилось: `df -h ~` в VM, безопасно чистятся `npm cache clean --force`
и `rm -rf ~/.cache/go-build`. Оборванный ENOSPC `npm install -g` может
оставить ссылки в `~/.npm-global/bin` переименованными в `.claude-XXXX` /
`.opencode-XXXX` — лечится `npm install -g --force @anthropic-ai/claude-code @opencode/cli`.
