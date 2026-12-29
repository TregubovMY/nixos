# Как работать день в день

Это растущая шпаргалка — не разовый документ. Сюда идёт ответ на любой
"а как тут..." вопрос, который возникает по ходу использования системы
(не при установке/изменении конфига — то в `INSTALL.md`/`NIX-HOWTO.md`).
Новый вопрос — новый раздел или строчка здесь, а не только ответ в чате.

## Переход → просмотр → редактирование

`z <часть-имени>` ([zoxide](https://github.com/ajeetdsouza/zoxide) —
запоминает часто используемые папки по частоте использования, учится
сама на обычных `cd`) → `y` ([yazi](https://yazi-rs.github.io/) —
файловый менеджер в терминале: vim-клавиши, превью картинок/видео/PDF/
архивов; при выходе `q` терминал остаётся в той папке, где вышли) →
`Enter`/`o` на файле открывает его в `$EDITOR` (LazyVim, `nvim`).

Ничего из этого не требует конфига под проект — просто `cd`-итесь и
открывайте файлы как обычно, zoxide сам учится.

## Neovim (LazyVim)

Стоковый LazyVim (как именно настроен и почему — `REFERENCE.md`, раздел
«Neovim») + язык-экстра для Ruby (`ruby_lsp`/`rubocop`/`vim-rails`).

**Подсказки по сочетаниям клавиш** — нажать `<Space>` (leader) и
подождать: всплывает попап [which-key](https://github.com/folke/which-key.nvim)
со всеми доступными дальше клавишами, сгруппированными по смыслу
(`<leader>f` — файлы, `<leader>g` — git, `<leader>c` — код и т.д.). Так
же работает для любого префикса: `g`, `[`, `]`, `z`, `<c-w>`. `<leader>?`
— keymaps только текущего буфера. `:WhichKey` — всё дерево целиком.

**Полный официальный список сочетаний (таблицами, с фильтром по
extras):** <https://www.lazyvim.org/keymaps> — смотреть разделы Core и
Core plugins; разделы для языков/расширений, которые не включены
(Python, DAP, testing и т.п.), не относятся к текущей установке.

`<leader>gg` — lazygit прямо в редакторе.

## Терминал

**direnv** грузит проектное окружение сам при `cd` в папку с `.envrc`
(настроено системно, `modules/home/direnv.nix`). Подробный построчный
вывод (`direnv: export +AR +AS +CC ...`) — это нормальная диагностика:
какие переменные добавились/исчезли при входе/выходе из папки, не
ошибка. `nix-direnv: Using cached dev shell` значит окружение не
пересобиралось, взято из кэша — быстро. Если вывод мешает:
```bash
export DIRENV_LOG_FORMAT=
```

**zellij** (мультиплексор) и **ghostty** (терминал) — настроены с
дефолтными сочетаниями апстрима, см. `REFERENCE.md`, раздел «Shell,
Zellij, Ghostty, direnv», если нужны детали/история решений.

## Версии языков (mise)

Home Manager добавляет `~/.npm-global/bin` в начало `PATH` при входе в
сессию, чтобы команды из глобального префикса npm были доступны по имени.
Если проектное окружение direnv заменяет `PATH`, zsh возвращает каталог
npm после загрузки окружения.

Глобальные версии (go/node/python) уже стоят после установки
(bootstrap в `modules/home/mise.nix`). Добавить/сменить версию для
конкретного проекта — обычный mise, работает как у всех:
```bash
mise use node@22         # в папке проекта — пишет .tool-versions/mise.toml
mise use -g go@1.26.9    # глобально — пишет в ~/.config/mise/config.toml
```
Если `mise install <язык>` вдруг пытается собирать из исходников
(долго, и часто падает без тулчейна) — см. `NIX-HOWTO.md`, там же рецепт
для совсем старых версий (например Ruby 2.5.1), которым нужен другой
GCC.

Если после чистки стора (`nix-collect-garbage`) `ruby`/`bundle` перестали
запускаться (в том числе в VM агента) — Ruby собран против удалённой
glibc; лечится пересборкой `mise uninstall ruby@X && mise install
ruby@X` на хосте. Подробности и профилактика — `NIX-HOWTO.md`, раздел
«Освободить место».

### Как обновить Codex CLI

`codex` из `~/.npm-global/bin` установлен как глобальный пакет npm
`@openai/codex`. Команда обновления с явным префиксом работает и в проектном
окружении, если в нём доступен npm:

```bash
npm install -g --prefix "$HOME/.npm-global" @openai/codex@latest
"$HOME/.npm-global/bin/codex" --version
```

Если обновление возвращает `EAI_AGAIN`, проверь доступность registry из того
же терминала командой `npm view @openai/codex dist-tags.latest`. При проверке
на `demiurge` запрос из песочницы Codex вернул `EAI_AGAIN`, а с хоста прошёл.

### Как проверить наличие libpq

`ldconfig -p` читает кэш glibc. На NixOS этого кэша обычно нет, а `psql`
находит `libpq.so.5` по записанному в бинарнике пути в Nix store. Чтобы
узнать путь библиотеки, которую использует `psql`, и проверить доступность
`libpq` для сборки в текущем окружении, выполни:

```bash
ldd /run/current-system/sw/bin/psql | grep libpq
pkg-config --modversion libpq
pkg-config --cflags --libs libpq
```

Home Manager добавляет каталог с `libpq.pc` в `PKG_CONFIG_PATH` через
`modules/home/mise.nix`, в частности для сборки Ruby-гема `pg`.

Если `ruby -rpg` выдаёт `libpq.so.5: cannot open shared object file`, а
`pkg-config` видит `libpq`, проверь `ldd` для указанного в ошибке `pg_ext.so`.
У гема, собранного вне Nix store, в `RUNPATH` может остаться путь к уже
удалённому экземпляру `libpq`. Для `pg 1.5.9` на Ruby 2.5.1 помогает
пересборка той же версии гема. Из каталога проекта с его окружением сборки:

```bash
mise exec ruby@2.5.1 -- gem pristine pg --version 1.5.9
mise exec ruby@2.5.1 -- ruby -rpg -e 'puts PG.library_version'
```

Пересборка проверена на временной копии установленного гема. Подробности
об исчезающих зависимостях из Nix store — в [NIX-HOWTO.md](NIX-HOWTO.md#после-чистки-не-запускается-rubybundle-из-mise).

## Docker / docker-compose

Работает как обычно — `docker compose up`/`docker-compose up` в папке
проекта. Под капотом это не настоящий Docker, а `podman` в
Docker-совместимом режиме (подробности и причины — `REFERENCE.md`,
раздел «podman + mise»). Логин в приватный registry — через Bitwarden,
см. `README.md`, таблица «Секреты».

Если rootless Podman пишет `unable to create a new pause process`, а
`podman system migrate` падает на отсутствующем `conmon.pid` под
`/run/user/$(id -u)/containers`, проверь процессы на хосте. На `demiurge`
полная перезагрузка очистила `/run`, но ошибка повторилась после запуска
Postgres и Redis. Процессы были живы, а их PID-файлы исчезли. Доступ
вернуло восстановление отсутствующих `pause.pid` и `conmon.pid` по живым
PID после проверки маркера `_PODMAN_PAUSE=1` и ID контейнеров в аргументах
`conmon`. Старые PID могут быть переиспользованы.

Причина на `demiurge` оказалась во встроенном терминале Android Studio.
Обёртка `bwrap` запускает его в отдельном пространстве имён пользователя с
общим с хостом `/run/user/$UID`. Из этого пространства имён чтение
`/proc/<pid>/environ` живого pause-процесса возвращает `Permission denied`.
Podman 6.1.4 воспринимает это как признак устаревшего PID и удаляет файлы
из общего каталога. Ошибка после этого видна и в обычных терминалах, в
том числе в RubyMine. Подробности в [Podman #29986](https://github.com/podman-container-tools/podman/issues/29986).
В конфигурации zsh для терминалов JetBrains задан `CONTAINER_HOST`, чтобы
`docker` (Podman) и дочерние скрипты работали через пользовательский API.
До применения конфигурации или в уже открытой вкладке JetBrains выполни:

```bash
export CONTAINER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"
docker ps
```

Если сокет перестал принимать соединения после падений API, после
восстановления PID-файлов выполни на хосте
`systemctl --user reset-failed podman.socket podman.service`, затем
`systemctl --user start podman.socket`.

`podman system reset` удаляет контейнеры, образы и тома.

## Базовые приложения для файлов

Системные ассоциации заданы в `modules/nixos/desktop-apps.nix` (`/etc/xdg/mimeapps.list`;
личный `~/.config/mimeapps.list` приоритетнее — если какой-то формат уже привязан там,
например PDF к браузеру, поменяйте через Nautilus → Свойства → «Открывать с помощью»):

- Картинки (PNG/JPG/WebP/GIF/SVG/AVIF/HEIC/BMP/TIFF) — **Loupe** (`loupe`).
- Видео и аудио (MP4/MKV/WebM/AVI/MOV/MP3/FLAC/OGG/WAV/M4A/Opus) — **mpv**.
- Обычный текст (TXT/LOG/MD) — **GNOME Text Editor** (`gnome-text-editor`, умеет выбирать кодировку CP1251/KOI8-R/UTF-8 при открытии и сохранении).
- XML / код — VS Code (`code файл.xml`) или neovim.
- Офисные документы (docx/xlsx/pptx/odt/ods/odp/rtf/csv) — **LibreOffice** (`libreoffice`, словари ru/en).
- PDF / DjVu / PS — **Evince**.
- Электронные книги и комиксы (EPUB/FB2/MOBI/AZW3/CBZ/CBR) — **Foliate**.
- Архивы (ZIP/7z/RAR/TAR/GZ/BZ2/XZ/ZST) — **File Roller** (`file-roller` + бэкенды `unzip`/`zip`/`_7zz`/`unrar`/`unar`).
- Шрифты (TTF/OTF/WOFF) — **GNOME Font Viewer**. Калькулятор — **GNOME Calculator**.
- Превью видео и картинок в Nautilus — `ffmpegthumbnailer` + `glycin-loaders`. После первого `switch`, если старые пустые превью закэшировались: `nautilus -q && rm -rf ~/.cache/thumbnails/`.

### Русские кодировки (имена файлов и старые Windows-архивы)

В системе включён полный набор локалей glibc (`i18n.supportedLocales = [ "all" ]` в
`hosts/common.nix`: `ru_RU.UTF-8`, `en_US.UTF-8`, `ru_RU.KOI8-R`, `ru_RU/ISO-8859-5` и др.,
а перекодировки `CP1251`/`CP866` работают через `iconv`, `unar`, `convmv`, `enca`). Если Windows-архив `.zip` упакован в CP866/CP1251
без флага UTF-8, обычный `unzip` создаёт файлы с «неверной кодировкой», которые GUI-программы
отказываются открывать:

- **Распаковать Windows-архив правильно:** `unar archive.zip` (автоопределение кодировки)
  или явно `unar -e CP866 archive.zip` / `7zz x -mcp=866 archive.zip` (или `1251`).
- **Починить уже распакованные битые имена на диске:** сначала просмотр без изменений,
  потом применение с `--notest`:
  ```bash
  convmv -f cp866 -t utf8 -r .              # или -f cp1251 (проверка)
  convmv -f cp866 -t utf8 -r --notest .     # переименовать
  ```
- **Содержимое текстового файла в CP1251/KOI8-R:** `enconv -L russian -x UTF-8 файл.txt`
  (или `iconv -f CP1251 -t UTF-8 in.txt > out.txt`). Neovim (`fileencodings`) и GNOME Text Editor
  открывают CP1251/KOI8-R напрямую.

## Claude: где запускать и как сменить аккаунт

Запуск: `ai` (хост), `aiv` (VM, `ai --vm`). Конфиг и логин — один, `~/.claude`;
сессии общие для хоста и VM (`claude --continue` подхватывает беседу и там, и там).

Кончились лимиты — сменить аккаунт можно только перелогином: `/login` внутри
claude (или `/logout`, затем `/login`). Переключатель нескольких аккаунтов
(`claude-use`) убран 2026-11-12 и лежит в ветке `claude-accounts`.

## opencode (корпоративный GLM)

opencode — версия 2 (`@opencode/cli`) из npm в `~/.npm-global`, как Claude
Code, не из nixpkgs (ставит `opencodeNpm` в `modules/home/mise.nix`, дальше
обновляется сам; команда `opencode` — обёртка в `desktop-apps.nix`). В VM то же
самое (`agent-npm-install`), конфиг — глобальный `~/.config/opencode/opencode.json`.

**Модели шлюза** opencode берёт сам: плагин `opencode-plugin-litellm` читает
`/v1/models`. Новая модель на шлюзе появляется
в `/models` без правок конфига. Список плагин держит в кэше
(`~/.cache/opencode-litellm`) и обновляет в фоне — новая модель видна со
следующего запуска.

Плагин стоит в `~/.npm-global` (ставит `opencodeNpm`), в `opencode.json` — путь
к нему, а не `пакет@latest`. Иначе opencode v2 ставит его сам при запуске
(~485 МБ, 20–40 с), а до конца установки на всё отвечает `Location plugins did
not finish activating`. В kandev это выглядело как «failed to refresh opencode
model». Пробовали и `opencode-models-discovery` (написан под v2): в
`opencode models`/ACP его модели не попадают — он опрашивает шлюз уже после
ответа, а kandev берёт список из первого ответа ACP.

**В kandev у профиля OpenCode в списке только стандартные модели.** kandev
держит свою копию opencode («managed runtime», `@opencode/cli`) и запускает её
изолированно — наш конфиг со шлюзом и плагином туда не попадает (проверено
2026-11-13: сам opencode в VM и с пустым окружением видит все модели шлюза).
Лечится переключением kandev на opencode из PATH (наш `~/.npm-global`,
источник «native»). Кнопки для этого в kandev 0.98 нет: выбор хранится в его
базе (`managed_runtime.opencode.selection`, поле `source`) и делается только
при самом первом запуске. Как переключить — `docs/AGENT-VM.md`, «opencode в VM».

`aio` — opencode на хосте, `aiov` — в VM (`ai --opencode [--vm]`,
`agent-vm opencode`). Модель — `glm-5.2` через корпоративный шлюз LiteLLM,
токен — файл `~/.config/agent-secrets/litellm-token` (README, «Секреты»).
На хосте `~/.config/opencode/opencode.json` ссылается на
`~/.config/nixos-local/opencode.json`. Правки действуют при новом запуске OpenCode.
Если OpenCode сообщает `Model unavailable: litellm/glm-5.2`, проверьте токен
шлюза и наличие `provider.litellm.models."glm-5.2"` в локальном JSON.
Явная запись с `"name": "GLM-5.2"` позволяет запустить модель, даже если
плагин её не обнаружил. VPN не нужен:
шлюз сейчас отвечает на публичном адресе (с VPN — на `172.22.201.2`, для VM
это разрешено исключением в прокси).

**`Configuration is invalid at .../.opencode/agents/<x>.md ... got "Read, Grep,
Glob, Bash" tools`.** В `.opencode/agents/` лежит агент в формате Claude Code
(`tools:` строкой, `model: sonnet`), а opencode ждёт `tools:` объектом. Такие
симлинки ставит `extras.sh` из llm-dev-template (ссылка на `.agents/agents/`);
пока он не умеет формат opencode — удалить симлинки из `.opencode/agents/`
(они сгенерированы и в `.git/info/exclude`).

## Как провести задачу через агента (спека → код → ревью)

Пошагово — `docs/AI-AGENTS.md`, «Процесс задачи». Коротко: задача в
kandev (текст тикета сначала через `scripts/scrub`) → «Спека» → вы
ревьюите → «Реализация» → ИИ-ревью → вы ревьюите код → «Отчёт» → «Архив».
Push и MR — всегда вручную.

## Запустить агента в VM там, где я работаю

`agent-vm up` (один раз после загрузки), затем из папки проекта: `aiv`
(= `agent-vm claude`). Папка должна быть в `agentVm.mounts` конфига хоста,
иначе claude стартует в домашней папке VM — `docs/AGENT-VM.md`.

## Удалённый доступ и передача файлов

Порты открыты (`modules/nixos/remote-access.nix`), но **само по себе открытый
порт ничего не отдаёт** — за каждым стоит свой секрет:

| Что | Порт | Чем защищено | Как пользоваться |
|---|---|---|---|
| Удалённый экран (VNC) | 5900/tcp | одноразовый пароль + свежий TLS-сертификат на сеанс; слушает только пока вы сами запустили | на этой машине: `remote-screen` (печатает адрес, логин `remote`, пароль; закрывается через 1 час или по Ctrl-C). `remote-screen -t 30m`, `--view-only` (только смотреть), `--real` (настоящий экран вместо виртуального монитора `VNC-1`) |
| SSH | 22/tcp | только ключ (пароль отключён), 3 попытки, fail2ban банит перебор | свой публичный ключ — в `~/.ssh/authorized_keys` этой машины; с другой: `ssh max@<адрес>` |
| Файлы (LocalSend) | 53317 tcp+udp | каждый входящий файл нужно подтвердить; PIN — в настройках LocalSend | открыть LocalSend, вкладка «Получить»; на телефоне/ноутбуке — то же приложение |
| Телефон (KDE Connect) | 1714–1764 | спаривание с подтверждением | свой модуль, firewall открывает сам |
| Orca Mobile (LAN) | 6768/tcp | спаривание по QR/ссылке в Orca Desktop (`orca pair --mobile`) | открыт в `remote-access.nix`, если включён `desktopApps.orca.enable` (только LAN при `lanOnly`) |

**Входящие SSH и Orca Mobile при включённом Throne (TUN-режим).** Если с другого
устройства в LAN соединение по SSH или Orca Mobile висит/падает, пока поднят Throne:
1. В Throne → **Настройки → Настройки TUN**: включить **Private Range Bypass**
   (`route_exclude_address`) с диапазонами `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`,
   `169.254.0.0/16` (плюс `100.64.0.0/10` для Tailscale); выключить **Auto Redirect**
   (на Linux его nftables-перехват ломает входящие на хост); при сохранении проблемы
   проверить с выключенным **Strict Route**.
2. В Throne → **Настройки маршрутизации**: выше proxy-правил добавить **Direct** для
   `geoip:private` (и своей LAN-подсети). Для **Orca Mobile через интернет (Orca Relay)**
   используются исходящие HTTPS/WSS к `onorca.dev` (`login.onorca.dev`, `relay.onorca.dev`,
   `*.relay.onorca.dev`) — добавить суффикс `onorca.dev` в **Proxy** (если блокируется
   провайдером) или в **Direct** (если прокси рвёт WebSocket).
3. Выключить и снова включить TUN (или **Restart Core**).
4. Быстрая проверка: временно выключить TUN на 10 с (изолирует Throne от firewall/sshd);
   проверить баны SSH: `sudo fail2ban-client status sshd`, и слушающие порты:
   `ss -ltnp | grep -E '22|6768'`.

**Подключиться к удалённому экрану этой машины** (с другого компьютера): VNC-клиент
(на Linux — Remmina, протокол VNC), адрес из вывода `remote-screen`, порт 5900,
логин `remote`, пароль из того же вывода. Клиент спросит про сертификат — это
сертификат на один сеанс, соглашайтесь. Не подключается через интернет? Так и
задумано — см. «Только своя сеть» ниже: наружу ходите через SSH-туннель
(`ssh -L 5900:localhost:5900 max@<адрес>`, затем VNC на `localhost:5900`).

**Подключиться С этой машины к другой:** Remmina (VNC/RDP/SSH), адрес и
пароль берёте на той стороне. Для VNC-сервера на другой Linux-машине — то же
`remote-screen`.

**Пароль LocalSend:** Настройки → «PIN» — тогда без PIN отправитель не сможет
начать передачу, даже если вы случайно нажмёте «принять».

**Только своя сеть.** По умолчанию порты открыты только для частных адресов
(`192.168/16`, `10/8`, `172.16/12`) — `remoteAccess.lanOnly = true`, включая
KDE Connect (1714–1764). Контейнеры podman на эти порты не пускает отдельное правило. Из
интернета достучаться нельзя; домашний роутер тоже закрывает вход. Открыть для
всех адресов: `remoteAccess.lanOnly = false;` в `hosts/<имя>/configuration.nix`
(и тогда обязательно держите fail2ban и ключи; VNC — по-прежнему только пока
запущен `remote-screen`). В кафе/общей сети `192.168.x.x` тоже «частная» —
там `remote-screen` лучше не запускать, а SSH остаётся только по ключу.

**Как открыть свой порт.** В `hosts/<имя>/configuration.nix` (или в модуле):
`networking.firewall.allowedTCPPorts = [ 8081 ];` — для всех адресов;
для одного интерфейса — `networking.firewall.interfaces."wlan0".allowedTCPPorts`.
После правки: `nix flake check --no-build`, `nixos-rebuild dry-build`, затем
`switch` (см. `docs/NIX-HOWTO.md`). Временно, до перезагрузки, без правки
конфига: `sudo iptables -I nixos-fw -p tcp --dport 8081 -j nixos-fw-accept`.
Посмотреть, что реально слушает машина: `ss -ltnup`.

## Русская раскладка: что работает и почему не всё

Для автоисправления слов, набранных в неверной раскладке, под Hyprland
подходит по заявленной совместимости [PowerSwitcher](https://github.com/illnar-io/power_switcher).
Он читает события клавиатуры через evdev и перепечатывает слова через
uinput. В текущей конфигурации он не установлен; CapsLock переключает
русскую и английскую раскладки вручную.

Горячие клавиши ломаются на русской раскладке по одной причине: программа получает
не «клавишу V», а букву «м». Единого переключателя «починить везде» нет — чинится
по слоям:

| Слой | Как | Статус |
|---|---|---|
| Hyprland (Win+…) | бинды привязаны к физической клавише (`resolve_binds_by_sym = false`) | работает |
| Ghostty (копировать/вставить, вкладки) | `keybind = ctrl+shift+physical:v=…` (`modules/home/ghostty.nix`) — физическая клавиша | добавлено 2026-10-20, проверить после `switch` |
| Neovim (нормальный режим: `й`=`q`, `ш`=`i`…) | `langmap` (`modules/home/neovim/lua/config/options.lua`) | добавлено 2026-10-20 |
| Браузер, Vimium | опция «Ignore keyboard layout» — см. ниже | настройка в расширении |
| GTK/Qt-приложения (Nautilus, LibreOffice, Chrome-меню) | сами пробуют латинскую раскладку для Ctrl+…; обычно работает | — |
| Консольные программы (`less`, `htop`, `man`, `q` для выхода), `Ctrl+R` в zsh | **не лечится**: терминал отдаёт им букву «й» или вообще ничего для Ctrl+«к». Переключите на английскую (CapsLock) | ограничение терминалов |

Если консольные программы на русской раскладке мешают сильно, остаётся тяжёлый путь:
Ghostty поддерживает протокол Kitty для клавиатуры, и программы, которые его знают
(neovim, helix, fish, zellij), получают физические коды клавиш; `less`/`htop`/zsh его
не знают.

## Vimium в браузере (работает и на русском)

Расширение: Vimium (Firefox: `vimium-ff`; Chrome — Vimium из магазина). Настройки →
Options (в Firefox `about:addons` → Vimium → Preferences; в Chrome правый клик по
значку → Options; «Ignore keyboard layout» лежит под ссылкой «Show advanced options» внизу страницы):

1. **Ignore keyboard layout** — включить. Vimium перестаёт зависеть от раскладки
   («forces the use of en-US QWERTY layout», из его `options.html`): `j`, `k`, `f`,
   `gt` работают и на русской, а текст в полях ввода печатается как обычно.
2. **Characters used for link hints** — оставить по умолчанию (`sadfjklewcmpgh`):
   после п. 1 подсказки набираются и на русской раскладке.
3. **Custom key mappings** — по умолчанию достаточно. Свои ставьте строками
   `map <клавиша> <команда>`, полный список команд — на странице `?` (Help).
4. **Excluded URLs and keys** — сайты со своими горячими клавишами, чтобы Vimium их
   не перехватывал (по одному шаблону в строке), например:
   ```
   https?://mail.google.com/*
   https?://docs.google.com/*
   https?://*.atlassian.net/*
   ```
   Для временного отключения на странице — `i` (режим вставки), выход — `Esc`.

Расширение хранит настройки в браузере (Firefox/Chrome Sync переносят их при входе в
аккаунт); в Nix они не лежат. На новой машине — п. 1–4 заново.

## Поиск по командам в zsh (история)

- **↑ / ↓** — поиск по истории по набранному началу (`zsh-history-substring-search`).
  Привязка теперь обеих форм стрелки (`^[[A` и `^[OA`): раньше срабатывала только одна,
  и в режиме терминала `application cursor` ничего не происходило.
- **Ctrl+R** — нечёткий поиск по всей истории через fzf (`programs.fzf`). Набираете
  любые куски команды, Enter вставляет её в строку. **Ctrl+T** — выбор файла,
  **Alt+C** — `cd` в каталог.
- Только на английской раскладке (см. выше про Ctrl+кириллица).
- Подсказка серым по истории — `zsh-autosuggestions` (→ или Ctrl+→ принять по слову).

Другие плагины, если нужно больше: `atuin` (история с контекстом: каталог, код
возврата, время; ищется по всем сессиям, умеет синхронизацию) — `programs.atuin.enable
= true`; `zsh-autocomplete` — меню автодополнения по ходу набора (заметно тяжелее, ломает
часть привязок). Сейчас не включены.

## Окна: прокрутка, фокус, размер, блокировка

- Колесо мыши теперь крутит окно **под курсором**, а печатает по-прежнему туда, куда
  последний раз кликнули (`follow_mouse = 2` в Hyprland). Раньше (`0`) крутилось
  окно в фокусе, даже если курсор над другим.
- **Изменение размера окон мышкой:** тянуть за границу или зазор между окнами
  (`resize_on_border = true`, `extend_border_grab_area = 15` в `modules/home/hyprland.nix`
  — перекрывает `resize_on_border = false` из `dms/layout.lua`), либо зажать
  `SUPER + правая кнопка мыши` в любом месте окна (`SUPER + левая кнопка` — перетаскивание).
- **RubyMine / JetBrains под Hyprland (залипание/захват курсора в окнах):**
  в `modules/home/hyprland.nix` заданы `input.float_switch_override_focus = 0`,
  `cursor.no_warps = true` и `no_initial_focus` для служебных XWayland-окон `win*`.
  Дополнительно можно перевести саму IDE на нативный Wayland: в RubyMine →
  `Help → Edit Custom VM Options...` добавить `-Dawt.toolkit.name=WLToolkit` и
  перезапустить IDE (проверить в `Help → About`: `sun.awt.wl.WLToolkit`). Если
  курсор залип на drag-and-drop — помогает `Esc` (аварийно: `SUPER + Tab` /
  смена рабочего стола или `hyprctl reload`).
- `Win+L` (и `Win+Alt+L` из набора DMS) — обычная блокировка экрана.

## Трекер времени

ActivityWatch стартует вместе с сессией (`modules/home/time-tracker.nix`): `aw-server` +
`awatcher` (окна и AFK, Wayland). Отчёты — http://localhost:5600 (вкладки Activity,
Timeline). Данные локальные: `~/.local/share/activitywatch`. Не видно данных:
`systemctl --user status aw-server awatcher`.

## Разбор инцидентов («кто сейчас это запросил?»)

Логи настроены в `modules/nixos/diagnostics.nix`; всё лежит в journald (хранится
до 2 месяцев / 4 GB), не в рассыпанных файлах.

- **Кто попросил SSH-ключ из Bitwarden.** `journalctl -t ssh-audit --since -10min`
  — одна строка на каждый запуск `ssh`: хост, каталог и цепочка родителей
  (`ssh <- git <- code <- ...`). Рядом `journalctl -t bitwarden --since -10min`:
  «Requesting sign approval», отпечаток хоста (сверить:
  `ssh-keygen -lf ~/.ssh/known_hosts`), таймаут/отказ. Оба лога сравнивать по времени.
- **Окно с паролем keyring.** `coredumpctl list | grep keyring` — упавший демон
  (падение не видно в обычном журнале), `journalctl -t gnome-keyring-daemon`.
  Демон, запущенный не PAM-ом (`ps -o args= -C gnome-keyring-daemon` без `--login`),
  стартует заблокированным; полный выход из сессии и вход через greeter лечит.
- **Падения вообще.** `coredumpctl info <pid>` — стек и сигнал.
- Если `ssh-audit` не пишет — нужен `nixos-rebuild switch` (правило в `/etc/ssh/ssh_config`).

## Известные баги (не наши, ждём фикса апстрим)

- **gnome-keyring 50.0 может упасть** на `OpenSession` (`assertion 'client' failed`
  → SIGABRT, найдено 2026-11-05): демон запускается заново без PAM и просит пароль.
  Лечение — полный перелогин. Повторится — смотреть обновление пакета в nixpkgs.
- **Иконка Bitwarden не всегда появляется в трее DMS.** Подтверждённый
  race condition в Quickshell (на котором DMS построен) —
  [issue #1190](https://github.com/quickshell-mirror/quickshell/issues/1190),
  фикс есть в открытом PR, не влит. Обход: перезапустить Bitwarden после
  полной загрузки DMS; системного фикса нет.
- **`/proc/pressure/io` (PSI) показывает ~40–90% «дискового давления»,
  хотя диск молчит** (найдено 2026-11-25 при разборе лагов): темы
  Ghostty/Electron-приложений (VSCode, Bruno), спящие в `io_uring_enter`,
  ядро ≥6.5 засчитывает как iowait, и PSI их считает стоящими на I/O —
  известная проблема ([разбор на LKML, 2026-04](https://lkml.iu.edu/2604.1/05350.html),
  у QEMU iothread то же). Признаки: счётчик копится с загрузки,
  `procs_blocked` > 0 при пустом D-state, diskstats/delayacct ≈ 0. Реальной
  нагрузки нет — не доверять io-PSI на этой машине (и в мониторинге), мерить
  диск по `diskstats`/`iostat`. Чинить нечем: нужен `IORING_ENTER_NO_IOWAIT`
  в самих приложениях.

## Горячие клавиши (сверх стандартных DMS)

| Клавиши | Действие |
|---|---|
| SUPER+/ | шпаргалка всех клавиш DMS |
| Win (короткое нажатие) | поиск приложений (лаунчер DMS); запасной — SUPER+Space |
| SUPER+E | файловый менеджер (Nautilus) |
| `y` (в терминале) | терминальный файловый менеджер yazi; при выходе (`q`) терминал остаётся в той папке |
| SUPER+T | терминал (ghostty) |
| SUPER+X | меню питания (выход, перезагрузка) |
| SUPER+L | заблокировать экран |
| SUPER+Tab | обзор всех окон DMS (выбрать мышью/стрелками) |
| SUPER+` | быстрый переключатель окон: держать SUPER, `/Tab — следующее (Shift — назад), отпустить левый SUPER — остаться, Esc — вернуться |
| CapsLock | переключить раскладку en/ru |
| Print / SHIFT+Print / SUPER+Print | скриншот области / экрана / окна |
| SUPER+SHIFT+Print | скриншот области с рисованием (swappy) |
| SUPER+SHIFT+R / SUPER+CTRL+R | запись области / экрана (повтор — стоп); скриншоты и записи лежат в `~/Pictures/Screenshots` |
| SUPER+ALT+T | перевести выделенный текст (Dialect) |
| Ctrl+Shift+C/V (в терминале) | копировать/вставить |

### Где менять сочетания

1. **Быстро, мышью:** SUPER+запятая → раздел Keybinds в настройках DMS — там
   поиск по всем сочетаниям и переопределение существующих.
2. **Навсегда и на всех машинах:** блок `NIXOS-MANAGED BINDS` в
   `modules/home/hyprland.nix` (там же сочетания из таблицы выше) — один
   `nixos-rebuild switch`, и они на месте. Формат:
   `hl.bind("SUPER + E", hl.dsp.exec_cmd("nautilus"))`. Править прямо файл
   `~/.config/hypr/dms/binds-user.lua` между строками `NIXOS-MANAGED` бесполезно:
   блок перезаписывается при каждой перестройке.
3. Файлы DMS (`~/.config/hypr/dms/binds.lua`) — его стандартные сочетания,
   их пишет сам DMS.

## FAQ

**«Картинка в картинке» (Firefox/Chrome) открывается обычным окном, не поверх.**
Правило окна в `modules/home/hyprland.nix` (блок `NIXOS-MANAGED WINDOWRULES`):
плавающее и закреплённое (`pin`) поверх всех рабочих столов, заголовок —
английский и русский вариант Firefox и вариант Chromium. Применяется после
`switch` (или `hyprctl reload`).

**Bitwarden запущен, а значка в трее нет** (при включённом «Enable tray icon»).
Гонка при входе: Bitwarden стартовал на секунду раньше службы трея DMS
(StatusNotifierWatcher) и второй раз значок не регистрирует. Исправлено
ожиданием службы трея перед автозапуском (`modules/home/hyprland.nix`,
drop-in к `app-bitwarden@autostart.service`). Сразу, без перезахода — закрыть
Bitwarden (File → Quit) и запустить снова.

**Дополнение ветки по номеру: `git checkout 1313<Tab>` → `feature/SENTINEL-1313`.**
Работает (`zstyle ':completion:*' matcher-list` в `modules/home/shell.nix`):
если по началу имени ничего не нашлось, zsh пробует без учёта регистра, по
частям через `/ - . _` и, наконец, по подстроке. Несколько совпадений
(например, локальная ветка и `origin/...`) — Tab ещё раз листает варианты.

**Скопировал в браузере, а в терминал вставляется пустая строка.** Так было с
`copy-on-select = clipboard`: щелчок в терминал — это крошечное выделение, и
Ghostty записывал его в буфер поверх скопированного. Теперь
`copy-on-select = true` (`modules/home/ghostty.nix`): выделение в терминале идёт
только в буфер средней кнопки. Из терминала в общий буфер — выделить и
`Ctrl+C`, вставить — `Ctrl+V`.

**По ssh в терминале Backspace «добавляет пробелы» / ломается перерисовка.**
Ghostty ставит `TERM=xterm-ghostty`, а на сервере такого terminfo нет.
Лечится опцией `shell-integration-features = ssh-env,ssh-terminfo`
(`modules/home/ghostty.nix`): при первом `ssh` terminfo ставится на сервер,
а если не вышло — `TERM` откатывается на `xterm-256color`. Применяется после
`nixos-rebuild switch` в новых окнах Ghostty. Срочно, без пересборки:
`TERM=xterm-256color ssh host`.

**Внутренний сервис `*.rnds.local`: `certificate verify failed (unable to get
issuer certificate)` в Ruby, а в браузере/`curl` всё открывается.** Корпоративные
CA RNDSOFT ставятся в систему, Firefox и Chrome из
`https://rnds.pro/certs/bundle_ca.crt` (`modules/nixos/packages/rndsoft-ca.nix`).
Если компания обновила бандл, сборка упадёт с несовпадением хеша — `make
certs-update`, затем `make switch`. Ruby (в отличие от `curl` и браузеров) не
верит промежуточному CA без корня, поэтому без этого бандла ломается первым.
Контейнеры и agent-VM системное хранилище не наследуют.

### Что делать, если терминал не находит openssl?

Для разового запуска используй `nix shell nixpkgs#openssl -c openssl version`.
Вместо `version` можно передать нужную подкоманду OpenSSL. После применения
конфигурации NixOS `openssl` доступен напрямую в терминале хоста.

В закреплённом nixpkgs отдельный OpenSSL GOST Engine не найден.
Пакет `gost` в nixpkgs — Go-прокси. Если нужен именно параметр
`openssl ... -engine gost`, понадобится собрать [gost-engine/engine](https://github.com/gost-engine/engine)
под версию OpenSSL в конфигурации.

### Как использовать рабочие секреты Bitwarden?

На `demiurge` машинный токен хранится в файле
`/etc/agent-vm/bws-token` с владельцем root и правами `0600`.
Команды на хосте читают этот файл через sudo. Для `bw-get` и `bw-copy`
имя записи должно быть уникальным среди доступных машинной учётке секретов.
Для `bw-run` у учётки должен быть доступ ровно к одному проекту
**Secrets Manager**.

Имена записей для команд задавай
как переменные окружения, например `APP_USER` и `APP_PASSWORD`.

| Команда | Результат |
|---|---|
| `bw-vm` | Обновляет настроенные секреты в запущенной VM вручную. При старте VM выдача запускается автоматически |
| `bw-run my-app --check` | Запускает команду с секретами проекта в переменных окружения. Машинный токен дочерней команде не передаётся |
| `bw-get APP_PASSWORD \| my-app --password-stdin` | Передаёт значение записи напрямую через stdin. Подставь команду, которая умеет читать пароль из stdin |
| `bw-get APP_PASSWORD APP_PASSWORD` | Записывает значение в переменную текущего Zsh без вывода |
| `bw-copy APP_PASSWORD` | Копирует значение записи в Wayland-буфер на одно чтение |

Чтобы получить значение в переменную Zsh, используй `bw-get ИМЯ ПЕРЕМЕННАЯ`.
При ошибке получения переменная сохраняет прежнее значение.
При `No accessible secret named …` проверь точное имя записи и право
машинной учётки на чтение её проекта в Secrets Manager.
В конструкции `cat $(bw-get ИМЯ)` при ошибке `cat` запускается без аргументов
и ждёт ввода с терминала. Выйти можно по `Ctrl+C`. При успешном чтении
`cat` воспримет значение секрета как имя файла.

Запускай через `bw-run` только команды, которым доверяешь их окружение.
У буфера обмена другое поведение: менеджер истории может прочитать секрет
первым и сохранить его. Перед `bw-copy` отключи историю буфера, если она
работает.

### Как пользоваться корпоративным LiteLLM (opencode)?

Нужны рабочий VPN (`nmcli connection up work`) и токен в
`~/.config/agent-secrets/litellm-token` (README, «Секреты»). Дальше просто
`opencode` — на хосте и в VM (`agent-vm shell opencode`), конфиг один
(`modules/home/opencode.nix`, модель `glm-5.2`). В VM до шлюза доходит только
`litellm.api.rnds.pro`; если там `403` от прокси — шлюз сменил адрес, правило в
`agent-vm.nix` (`172.22.201.2`) нужно обновить. Проверка без агента:
`curl -s https://litellm.api.rnds.pro/v1/models -H "x-litellm-api-key: $(cat ~/.config/agent-secrets/litellm-token)" | head -c 200`.

## Разное (2026-11-13)

- **Клик по уведомлению или значку в трее переключает на окно**, даже если оно
  на другом рабочем столе (`misc.focus_on_activate`, раньше окно только
  подсвечивалось).
- **Экран входа повторяет раскладку мониторов и курсор сессии**: раскладка,
  настроенная в DMS (Settings → Displays), копируется greeter'у при каждом
  старте greetd — после изменения раскладки экран входа обновится со
  следующей загрузки (`modules/nixos/greetd.nix`).
- **Настройки DMS из интерфейса → на новую машину**: `make dms-save` снимает
  текущие настройки в `modules/home/dms/settings.json` (закоммитить) и
  обои/погоду/ночной режим в `~/.config/nixos-local/dms-session.json`. На
  свежей установке они подкладываются, если своих файлов ещё нет; дальше DMS
  правит их сам, как обычно.
- **docker-compose теперь rootless**: `DOCKER_HOST` указывает на
  пользовательский сокет podman, системный `/run/docker.sock` выключен (он
  давал root без пароля). Образы и тома, созданные раньше через системный
  сокет, из rootless не видны — пересоздать (`sudo podman volume ls` покажет
  старые).
- **Claude Code на хосте выполняет команды в песочнице** (bubblewrap): нет
  доступа к `~/.ssh`, Bitwarden, `agent-secrets`; запись — в папку проекта и
  кэши. `git push/fetch/pull` и `docker/podman` идут мимо песочницы по
  обычным правилам. Если команде песочница мешает, Claude повторит её вне
  песочницы через обычный запрос разрешения. Настройка —
  `modules/nixos/claude-managed.nix`.
- **Обновление агентов — только руками**: `make agents-update` (хост),
  `agent-vm update` (VM). Плагин моделей opencode закреплён по версии
  (`opencode.litellmPluginVersion` в `modules/nixos/opencode.nix`).
- **Общие Postgres и Redis — обычные контейнеры** (с 2026-11-15):
  `dev-postgres` и `dev-redis` видны в `docker ps`, логи — `docker logs
  dev-postgres`, остановить/запустить — `docker stop/start`. Поднимаются сами
  при входе в сессию (`systemctl --user status dev-databases`). Адреса прежние:
  `127.0.0.1:5432` и `:6379`.
- **virt-manager спрашивает пароль** (с 2026-11-15): при запуске, когда
  подключается к `QEMU/KVM`, появляется окно polkit с паролем пользователя;
  ответ помнится несколько минут. То же для `virsh -c qemu:///system` в
  терминале. Группа `libvirtd` убрана: она давала root без пароля любому
  процессу пользователя.

## Как проверить, что занимает оперативную память

- `free -h` — смотри на `available`: это оценка памяти, которую можно
  выделить приложениям без свопа, включая часть кэша, которую ядро может освободить.
- `systemd-cgtop -b -n 1 -m --depth=8` — расход по группам процессов.
  Родительская группа включает дочерние. VM агента и её virtiofsd
  видны в отдельных сервисах.
- `cat /proc/pressure/memory` — если `avg10`, `avg60` и `avg300`
  около нуля, процессы в эти интервалы практически не ждали освобождения памяти.
- В Firefox `Shift+Esc` открывает `about:processes`. Колонка «Память»
  показывает расход по процессам, строка «Расширения» объединяет все
  расширения. PID помогает сопоставить веб-процесс из `ps` с сайтом.
  [Справка Mozilla](https://support.mozilla.org/en-US/kb/task-manager-tabs-or-extensions-are-slowing-firefox)

- **Как запустить Windows 11 в окне на NixOS?** В `virt-manager` выберите QEMU/KVM и создайте VM из [ISO Microsoft](https://www.microsoft.com/software-download/windows11). Выделите 4 vCPU, 8 ГиБ ОЗУ и 80 ГиБ на диске с запасом места. Перед установкой откройте настройки VM и проверьте UEFI с Secure Boot, TPM 2.0 (Emulator), диск SATA, сеть e1000e и дисплей SPICE. Двойной щелчок по VM открывает её экран.
