# Nix: как сделать базовые вещи

Все команды — из корня репозитория (`~/code/nixos`). Любое изменение
конфигурации = правка `.nix`-файла → проверка → применение → коммит.

## Применить изменения

```bash
make check                                       # = nix flake check --no-build, секунды; ловит ошибки
sudo nixos-rebuild switch --flake .#$(hostname)  # собрать и переключиться
```

| Команда | Что делает |
|---|---|
| `nixos-rebuild switch` | применить сейчас и сделать версией по умолчанию в меню загрузки |
| `nixos-rebuild test` | применить сейчас, но после перезагрузки вернётся прошлая — для экспериментов |
| `nixos-rebuild boot` | применится только после перезагрузки |
| `nixos-rebuild dry-build` | показать, что будет скачано/собрано, ничего не меняя |

Flake видит только файлы, известные git: новый файл сначала `git add`
(коммитить не обязательно).

### Локальные настройки и `make`

Личное и корпоративное (идентичность git, CA, DNS VPN, папки VM) лежит вне git,
в `~/.config/nixos-local/` (README, «Локальные настройки»). Чтобы сборка их
увидела, собирать через `make`: `make check`, `make dry HOST=<имя>`,
`make switch HOST=<имя>` — он добавляет `--override-input local
path:~/.config/nixos-local`. Голый `sudo nixos-rebuild switch --flake .#<имя>`
соберёт систему без них (и предупредит). Новая личная настройка — в
`~/.config/nixos-local/default.nix` (это обычный модуль NixOS) и обновить копию
в Bitwarden; новый **механизм** с опцией — в репозиторий, значения — туда.

## Откатиться

- В меню загрузки выбрать предыдущую версию (их там несколько).
- Или: `sudo nixos-rebuild switch --rollback`.
- Посмотреть версии: `nix-env --list-generations -p /nix/var/nix/profiles/system`.

## Найти пакет

```bash
nix search nixpkgs ripgrep          # или https://search.nixos.org/packages
```
Несвободные (unfree) пакеты `nix search` не показывает — проверять так:
`NIXPKGS_ALLOW_UNFREE=1 nix eval --impure nixpkgs#vscode.version`.

## Добавить программу

**Для всех пользователей / системную** — в список `environment.systemPackages`
подходящего модуля в `modules/nixos/`:
- базовые CLI — `modules/nixos/base.nix`;
- десктопные приложения — `modules/nixos/desktop-apps.nix`.

```nix
environment.systemPackages = with pkgs; [
  ripgrep
  htop   # ← новая строка
];
```

**Только для себя (пользователя max)** — `home.packages` в модуле
`modules/home/` (например `modules/home/shell.nix`):

```nix
home.packages = with pkgs; [ jq ];
```

Попробовать без установки: `nix shell nixpkgs#cowsay -c cowsay hi` или
`nix run nixpkgs#cowsay -- hi`.

## Настроить программу

Сначала поискать готовую опцию — у многих программ есть модуль:
- системные: https://search.nixos.org/options (`services.*`, `programs.*`);
- пользовательские (home-manager): https://home-manager-options.extranix.com
  (`programs.git.*`, `programs.zsh.*`, …).

Пример — свой алиас в zsh (`modules/home/shell.nix`):
```nix
programs.zsh.shellAliases.ll = "eza -la";
```

## Поставить готовый бинарник с GitHub (не из nixpkgs)

Сначала всегда проверить `nix search nixpkgs <имя>` — если пакета там
нет (частый случай для узких/новых инструментов), оборачивать бинарник
в свою derivation в `modules/nixos/packages/<имя>.nix`
(правило — CLAUDE.md "Правила для пакетов"), не качать и не запускать
руками: тогда он версионируется, попадает под `nix-collect-garbage` как
обычный пакет, и `autoPatchelfHook` сам поправит ему динамический
линковщик/RPATH под NixOS (без этого готовый Linux-бинарник не
запустится — NixOS не FHS-дистрибутив, см. раздел про `nix-ld` в
system-plan.md).

Готовый рабочий пример в этом репо — `modules/nixos/packages/kandev.nix`
(скачивает прямо с реестра npm, но техника для GitHub releases та же):

```nix
{ lib, stdenv, fetchurl, autoPatchelfHook }:

stdenv.mkDerivation rec {
  pname = "мой-инструмент";
  version = "1.2.3";

  src = fetchurl {
    url = "https://github.com/<owner>/<repo>/releases/download/v${version}/<asset>-linux-x64.tar.gz";
    hash = ""; # см. ниже, как получить
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ]; # если бинарнику нужен libstdc++ и т.п.

  installPhase = ''
    mkdir -p $out/bin
    cp мой-инструмент $out/bin/
  '';

  meta = {
    description = "...";
    homepage = "https://github.com/<owner>/<repo>";
    platforms = [ "x86_64-linux" ];
  };
}
```

Получить `hash` (nix откажется собирать с пустым — подскажет реальный
при первой попытке, либо сразу так):
```bash
nix store prefetch-file --json https://github.com/<owner>/<repo>/releases/download/v1.2.3/<asset>-linux-x64.tar.gz | jq -r .hash
```

Подключить: `environment.systemPackages` нужного модуля в
`modules/nixos/` через `pkgs.callPackage ./packages/<имя>.nix { }`
(как `kandev.nix` подключён в `modules/nixos/agent-vm.nix`).

Если инструмент нужен **разово, не как часть системы** — быстрее без
derivation вообще, раз `nix-ld` уже включён (`modules/nixos/nix-ld.nix`):
```bash
curl -LO https://github.com/<owner>/<repo>/releases/download/v1.2.3/<asset>-linux-x64.tar.gz
tar xzf <asset>-linux-x64.tar.gz && ./мой-инструмент   # просто запускается
```
Минус — не версионируется и не защищён от `nix-collect-garbage`
(обычный файл в `$HOME`), годится только для одноразовой/временной штуки.

## Старый компилятор для конкретного проекта

Симптом: `mise install ruby@2.5.1` (или любой другой старый язык/гем с
native extensions) падает на сборке с ошибками вида "incompatible pointer
types" / "too many arguments to function", хотя тулчейн (gcc/make/headers)
в системе есть. Причина: код писался под старые версии GCC, где это было
предупреждением; современный GCC (14+, у нас системный — 15.x) по
умолчанию делает такие предупреждения ошибками. Патчить старый код
нецелесообразно — возьми для **этого одного проекта** старый GCC из
nixpkgs, не трогая системный компилятор остальной системы.

**Важно**: `nix-shell -p gcc13 ...` НЕ работает надёжно — другие пакеты в
том же списке могут транзitively притащить системный gcc раньше в PATH, и
`gcc --version` всё равно покажет 15.x (проверено живьём). Правильно —
переопределить весь `stdenv` целиком через готовый nixpkgs-атрибут
`pkgs.gcc13Stdenv` (есть `gcc49Stdenv` … `gccNNStdenv` под почти любую
версию):

Разовая проверка:
```bash
nix-shell -E '
  let pkgs = import <nixpkgs> {};
  in pkgs.mkShell.override { stdenv = pkgs.gcc13Stdenv; } {
    packages = with pkgs; [ gnumake autoconf bison patch gnum4 perl
      zlib.dev readline.dev libyaml.dev libffi.dev gdbm.dev ncurses.dev libxcrypt ];
  }
' --run 'mise install ruby@2.5.1'
```

Постоянно для проекта — `shell.nix` в его корне (direnv уже настроен
системно, см. `modules/home/direnv.nix`, так что всё активируется само
при `cd`):
```nix
# shell.nix
let pkgs = import <nixpkgs> {};
in pkgs.mkShell.override { stdenv = pkgs.gcc13Stdenv; } {
  packages = with pkgs; [ gnumake autoconf bison patch gnum4 perl
    zlib.dev readline.dev libyaml.dev libffi.dev gdbm.dev ncurses.dev libxcrypt ];
}
```
```bash
echo "use nix" > .envrc
direnv allow
```
Дальше просто `cd` в проект — gcc13 и остальной тулчейн на PATH
автоматически, остальные проекты это не затрагивает.

## Собрать пакет, который блокируют без прокси (RubyMine и т.п.)

Симптом: `nixos-rebuild`/`nix build` падает на `fetchurl` с HTTP 451 или
обрывом соединения — сайт пакета блокирует запросы из РФ без VPN/прокси
(так ведёт себя `download.jetbrains.com` для RubyMine, см. комментарий
над `desktopApps.rubymine.enable` в `modules/nixos/desktop-apps.nix` и
`hosts/common.nix`). Запуск
`nixos-rebuild` обычным образом не подхватывает прокси автоматически:
`nix-daemon` — отдельный systemd-сервис со своим окружением, он не видит
`HTTP_PROXY`/`HTTPS_PROXY` из графической сессии (их выставляет Throne,
см. `docs/throne-routing.md` в репозитории gg-wp — и то только пока
Throne запущен, не постоянно).

Постоянно прописывать прокси в `nix.conf` **не стоит** — тогда вообще
любая сборка fixed-output-деривации (не только эта) будет падать с
connection-refused в момент, когда Throne не запущен (например, сразу
после перезагрузки, до логина). Передавать его нужно только на одну
конкретную команду через `impure-env` (`man nix.conf`) — а он действует
только для **trusted users**. Отдельно делать себя trusted-user в
`nix.conf` не нужно: `root` в нём уже по умолчанию (встроенное поведение
Nix, не наша настройка), а `nixos-rebuild switch`/`build-vm` в этом
репозитории и так всегда запускается через `sudo` — демон уже видит
вызывающего как root.

**`make switch HOST=<host>` и `make vm HOST=<host>` делают это сами** —
проверяют живым TCP-коннектом на `127.0.0.1:2080` (локальный listener
Throne), и если он поднят, сами подставляют `impure-env` на эту одну
команду; если нет — печатают явно, что собирают без прокси (значит
RubyMine и подобное может упасть 451), и собирают как обычно. Ничего
вручную передавать не нужно — но и неявной магии нет: перед сборкой
всегда видно одну строку `==> ...`, какой путь был выбран. Детали — сам
`Makefile`, цель `with_proxy_if_up`.

Если нужно собрать/проверить фикс отдельно, без полного switch/vm —
дешевле всего прямой сборкой одного пакета (не всей системы), тем же
приёмом вручную:
```bash
sudo env NIX_CONFIG=$'extra-experimental-features = configurable-impure-env\nimpure-env = http_proxy=http://127.0.0.1:2080 https_proxy=http://127.0.0.1:2080' \
  nix build nixpkgs#jetbrains.ruby-mine --no-link
```
`configurable-impure-env` нужен обязательно: без этой экспериментальной
возможности Nix молча игнорирует `impure-env` (предупреждение «Ignoring setting
'impure-env'»).
(`env`, а не просто `sudo VAR=... команда` — `sudo` не раскрывает
`VAR=значение` перед собственной командой как обычный шелл, нужен
отдельный процесс `env`, который выставит переменную и передаст
управление дальше). Порт `2080` — `inbound_socks_port` в собственной БД
Throne, `~/.config/Throne/config/throne.db`; проверить, вдруг поменяли в
UI Throne (тогда и `Makefile`'ный `PROXY_PORT` поправить). Работает
только потому, что `fetchurl` в nixpkgs уже сам объявляет
`http_proxy`/`https_proxy` в своих `impureEnvVars`
(`lib.fetchers.proxyImpureEnvVars`) — на стороне самого пакета ничего
менять не нужно.

## Добавить свой модуль

1. Создать `modules/nixos/<тема>.nix` (системное) или `modules/home/<тема>.nix`
   (пользовательское):
   ```nix
   # Зачем этот модуль и почему так (правило репозитория — CLAUDE.md).
   { pkgs, ... }:
   {
     services.tailscale.enable = true;
   }
   ```
2. Подключить: системный — в `imports` в `hosts/common.nix` (для всех
   машин) или в `hosts/<машина>/configuration.nix` (только для неё);
   пользовательский — в `home-manager.users.max.imports` в `hosts/common.nix`.
3. `git add`, `make check`, `nixos-rebuild switch`.

## Отличие одной машины от другой

Общее — `hosts/common.nix`; только для одной машины — её
`hosts/<имя>/configuration.nix`:
```nix
{
  imports = [ ../common.nix ];
  networking.hostName = "work-pc";
  desktopApps.rubymine.enable = true;   # например, только здесь
}
```
Новая машина — просто `bin/install-host <имя> <диск>` (`INSTALL.md`).

## Обновить версии пакетов

Версии всего зафиксированы в `flake.lock`.
```bash
nix flake update                  # обновить всё (nixpkgs, home-manager, …)
nix flake update nixpkgs          # только nixpkgs
make check && sudo nixos-rebuild switch --flake .#$(hostname)
git add flake.lock && git commit -m "flake.lock: update nixpkgs"   # отдельным коммитом
```
Если после обновления что-то сломалось — откат (выше) и `git checkout flake.lock`.

Один транзитивный input (чужой input внутри другого) обновляется по пути:
`nix flake update lanzaboote/rust-overlay`. Голое `nix flake update rust-overlay`
ничего не сделает: он не корневой.

### Свой пакет (`modules/nixos/packages/<имя>.nix`)

Версии пакетов, которых нет в nixpkgs (kandev, Throne и т.п.), `flake.lock`
не трогает: версия и хеш лежат в самом `.nix`.

1. Поменять `version = "…"`.
2. Получить новый хеш:
   - tarball/релиз с GitHub: `nix store prefetch-file --json <url> | jq -r .hash`;
   - npm-пакет (kandev): `dist.integrity` из реестра,
     `curl -s https://registry.npmjs.org/<пакет>/<версия>` (поле `"integrity"`);
   - или `hash = "";` — сборка упадёт и покажет верный хеш.
3. Поправить версию в комментарии над деривацией (источник и версия там
   обязательны, см. `CLAUDE.md`).
4. `nix flake check --no-build`, затем коммит `chore(<имя>): <старая> -> <новая>`.

`switch` не перезапускает работающую VM: пакет, который живёт в agent-VM
(kandev), подхватится после `agent-vm down && agent-vm up`.

## Освободить место

```bash
sudo nix-collect-garbage --delete-older-than 14d   # удалить старые версии системы и мусор
nix store optimise                                 # склеить одинаковые файлы
```
Автоочистка раз в неделю уже включена (`modules/nixos/nix-settings.nix`).
После удаления старых версий откатиться на них уже нельзя.

### После чистки не запускается ruby/bundle из mise

Симптом: `ruby`/`bundle` (или `rspec`, `dev_spec.rb` и т.п.) не стартуют
— «No such file or directory» у интерпретатора, хотя файл на месте. Так
бывает и в VM агентов: она монтирует `~/.local/share/mise/installs`
read-only, так что сломан сам Ruby хоста.

Причина: mise компилирует Ruby локально (`MISE_RUBY_COMPILE`,
`modules/home/mise.nix`), и gcc вшивает в RUNPATH бинарника пути
`/nix/store/…-glibc-X/lib` (+ libxcrypt, gcc-lib). Для сборщика мусора
Nix это просто текст в файле вне стора, а не ссылка — после
`nix-collect-garbage`/обновления nixpkgs старая glibc удаляется и Ruby
ломается. Проверка:
```bash
readelf -d ~/.local/share/mise/installs/ruby/X/bin/ruby | grep RUNPATH
ls <путь-из-RUNPATH>      # нет такого каталога → это оно
```
Лечение (на хосте, не в VM), пара минут:
```bash
mise uninstall ruby@X && mise install ruby@X
```
Профилактика (кастомных GC-root скриптов намеренно нет): не чистить
стор агрессивно — `--delete-older-than 14d`/`30d`, а не `-d`; старая
glibc живёт, пока на неё ссылается любое поколение системы/профиль.
Это снижает шанс поломки, но не исключает — после крупного обновления
nixpkgs + очистки пересобрать Ruby всё равно может понадобиться.
Для современных версий Ruby альтернатива — Ruby из nixpkgs через
`devShell`/direnv (стор сам держит зависимости); для EOL-версий вроде
2.5.1 в nixpkgs его нет.

## Секреты

Пароли, ключи и токены **не кладутся в репозиторий** (он публичный): они в
Bitwarden. В конфиге — только ссылки на файлы с ними.

## Если что-то не собирается

Читать ошибку до конца: в ней файл и строка, но причина может быть в
модуле, который этот файл подключает. Полезно:
```bash
nix eval .#nixosConfigurations.$(hostname).config.services.openssh.enable   # значение любой опции
nix repl                                                                    # :lf . — интерактивно
```

### После аварийного выключения: `file is empty (possible filesystem corruption)`

Питание пропало или машина зависла во время сборки/вычисления — файлы,
записанные в последние секунды, могут остаться нулевой длины (случилось
2026-11-15: 40 пустых `.drv` в `/nix/store`, пустые объекты в `.git` и 19
обнулённых файлов в рабочем каталоге). Nix считает такие пути годными и сам их
не перезаписывает, поэтому сборка падает на каждом по очереди.

```bash
find /nix/store -maxdepth 1 -name '*.drv' -empty | wc -l     # сколько повреждено
# Перезаписать на месте (только вычисление, систему не трогает). `--repair`
# разрешён только root. Запустить и с локальными настройками, и без: у
# вариантов разные .drv.
sudo nix eval --repair --raw .#nixosConfigurations.$(hostname).config.system.build.toplevel.drvPath \
  --override-input local path:$HOME/.config/nixos-local
sudo nix eval --repair --raw .#nixosConfigurations.$(hostname).config.system.build.toplevel.drvPath
```

Предупреждения `removing corrupted link "/nix/store/.links/…"` при этом —
нормально: Nix убирает испорченные записи дедупликации. Что **не** помогает:
`nix-store --delete --ignore-liveness` — `.drv`, из которых собрана работающая
система, он удалять отказывается («still alive»). Проверить остальное
хранилище целиком (долго): `sudo nix-store --verify --check-contents`.

Git после того же сбоя (`bad object HEAD`, `object file … is empty`): сначала
копия каталога, затем `find .git/objects -type f -empty -delete`, вернуть
`.git/refs/heads/<ветка>` на последний целый коммит (`.git/logs/HEAD`) и
достать обнулённые рабочие файлы из индекса: `git checkout-index -f -- <файлы>`
(индекс и давно записанные объекты сбой переживают).
