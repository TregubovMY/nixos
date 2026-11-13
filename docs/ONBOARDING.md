# Погружение в репозиторий: Nix с нуля и карта конфигурации

Для человека, который не знает Nix и хочет понимать этот репозиторий хотя бы
на базовом уровне. Ориентир: **2 вечера** (6–10 часов) чтения и пары
упражнений. Для задач «как сделать X» есть `docs/NIX-HOWTO.md`, этот файл —
про «как это устроено и с чего начать читать».

Правило чтения: не пытайтесь понять всё. Хватит уметь **найти, где что
настроено**, и безопасно поправить одну строку.

## 1. Что такое Nix и зачем он здесь

- **Nix** — язык описания (почти как JSON с функциями) и менеджер пакетов.
- **NixOS** — Linux, вся конфигурация которой (пакеты, сервисы, пользователи,
  загрузчик) описана файлами `.nix`. Систему не «настраивают руками», а правят
  файл и пересобирают.
- **Зачем это здесь:** конфиг лежит в git, систему можно собрать заново на
  другой машине (`docs/INSTALL.md`), откатиться на прошлую версию, проверить
  изменение в виртуалке до применения.
- **home-manager** — то же самое для настроек пользователя (zsh, git,
  терминал, Hyprland). Системное — в `modules/nixos/`, пользовательское — в
  `modules/home/`.
- **flake** — «проект» Nix: `flake.nix` перечисляет, откуда брать зависимости
  (`inputs`) и что собирается (`outputs`). `flake.lock` закрепляет точные
  версии, как lock-файл в npm.

Главная идея: **декларативность**. Вы пишете, *что* должно быть
(`services.openssh.enable = true;`), а не *какие команды выполнить*.

## 2. Язык Nix за 10 минут

Откройте любой маленький файл, например `modules/home/zoxide.nix`, и сверяйте.

```nix
{ ... }:                      # файл — функция: принимает аргументы, возвращает значение
{
  programs.zoxide = {         # набор атрибутов (как объект/словарь): имя = значение;
    enable = true;
    enableZshIntegration = true;
  };
}
```

| Конструкция | Смысл | Пример из репозитория |
|---|---|---|
| `{ a = 1; b = 2; }` | набор атрибутов (словарь). Каждая пара кончается `;` | везде |
| `a.b.c = 1;` | то же, что `a = { b = { c = 1; }; };` | `programs.mise.enable = true;` |
| `[ "a" "b" ]` | список, элементы через пробел, **без запятых** | `extraGroups = [ "wheel" "docker" ];` |
| `{ pkgs, lib, ... }: ...` | функция с именованными аргументами; `...` = «и остальные» | начало почти каждого модуля |
| `let ... in ...` | локальные переменные | `hosts/common.nix`, `agent-vm.nix` |
| `"текст ${x}"` | подстановка значения в строку | `"${home}/.config"` |
| `''...''` | многострочная строка (часто — кусок shell-скрипта) | `home.activation.*` |
| `''${x}` внутри `''...''` | экранирование: оставить `${x}` как есть для shell | `modules/home/shell.nix` |
| `with pkgs; [ git curl ]` | «брать имена из pkgs», чтобы не писать `pkgs.` | `environment.systemPackages` |
| `inherit x;` | сокращение для `x = x;` | `flake.nix` |
| `./file.nix`, `../x` | пути; относительные к текущему файлу | `imports = [ ./disk-config.nix ];` |
| `a // b` | слить два набора | `modules/nixos/agent-vm.nix` |
| `# ...` | комментарий | везде, они подробные |

Две ловушки новичка: забытая `;` в конце строки (самая частая ошибка) и то,
что flake **не видит файлы, которые не добавлены в git** (`git add` нового
файла, коммитить не обязательно).

## 3. Модульная система NixOS: как собирается конфиг

Каждый `.nix` из `modules/` — **модуль**: небольшой кусок, который что-то
включает или настраивает. Система собирает их **все вместе** и сливает в одну
конфигурацию.

- `imports = [ ... ];` подключает другие модули.
- **Опции** — настройки с типом и значением по умолчанию
  (`services.openssh.enable`, `networking.hostName`). Вы их *задаёте*, а
  определены они в NixOS. Найти опцию: <https://search.nixos.org/options>.
- Один и тот же список можно задавать из разных файлов — NixOS сольёт его
  (`environment.systemPackages` дополняется отовсюду).
- А вот одно и то же **скалярное** значение (`true`/строка) из двух мест
  вызовет ошибку `has conflicting definition values`. Лечат приоритетом:
  - `lib.mkDefault x` — «значение по умолчанию, любой может переопределить»
    (`hosts/common.nix`: `agentVm.enable = lib.mkDefault true;`);
  - `lib.mkForce x` — «принудительно, побеждает всех»;
  - `lib.mkIf условие { ... }` — «включать только если условие».

  Этот случай ловит `dry-build`, но не `flake check` (подробно — `CLAUDE.md`).

Поэтому в репозитории так много маленьких файлов: каждый отвечает за одну тему
и подключается одной строкой в `imports`.

## 4. Карта репозитория

```
flake.nix                  точка входа: inputs (откуда зависимости) и outputs
flake.lock                 закреплённые версии зависимостей (руками не правим)
hosts/
  common.nix               общее для ВСЕХ машин: список модулей, пользователь max
  mimir/ demiurge/         конкретные машины: имя + мелкие отличия
  disk-config.nix          раскладка диска (передаётся при установке)
modules/
  nixos/                   СИСТЕМНЫЕ модули (сервисы, пакеты на всю систему)
    packages/              свои деривации пакетов (то, чего нет в nixpkgs)
  home/                    ПОЛЬЗОВАТЕЛЬСКИЕ модули (home-manager): shell, git, hyprland...
bin/                       наши скрипты (agent-vm, ai, claude-sync, install-host)
tests/                     тест для bin/ai
docs/                      документация (таблица — в README.md и CLAUDE.md)
system-plan.md             архитектура и «почему так»
CLAUDE.md                  правила работы с репозиторием (для агента и для вас)
Makefile                   короткие команды: make check, make dry, make switch
```

**Как это склеивается:** `flake.nix` находит каждую папку `hosts/<имя>/` →
`hosts/<имя>/configuration.nix` импортирует `hosts/common.nix` →
`common.nix` перечисляет системные модули (`imports`) и пользовательские
(`home-manager.users.max.imports`).

**Куда что класть** — таблица в `CLAUDE.md`, раздел «Структура модулей».

## 5. Что где настроено (по темам)

| Хочу понять... | Читать |
|---|---|
| какие пакеты стоят | `modules/nixos/desktop-apps.nix`, `base.nix`, `modules/home/*.nix` |
| как грузится система и шифруется диск | `modules/nixos/boot.nix`, `secure-boot.nix`, `disko-luks-btrfs.nix` |
| рабочий стол (Hyprland, DMS, горячие клавиши) | `modules/nixos/hyprland.nix`, `modules/home/hyprland.nix` |
| терминал, zsh, git | `modules/home/shell.nix`, `ghostty.nix`, `zellij.nix` |
| редактор | `modules/home/neovim.nix` и `modules/home/neovim/` (Lua-конфиг LazyVim) |
| языки (ruby/node/go) | `modules/home/mise.nix` |
| контейнеры и базы данных | `modules/nixos/podman.nix`, `dev-databases.nix` |
| песочница для AI-агентов | `modules/nixos/agent-vm.nix`, `bin/agent-vm`, `docs/AGENT-VM.md` |
| обёртка Claude Code (базовые настройки, MCP) | `modules/nixos/packages/claude-code.nix`, `bin/claude-sync` |
| opencode и корпоративный LiteLLM | `modules/home/opencode.nix`, `docs/AI-AGENTS.md` |
| сеть, VPN, прокси | `modules/nixos/base.nix`, `docs/REFERENCE.md` (раздел про Throne) |
| SSH-доступ к машине | `modules/nixos/remote-access.nix` |
| секреты | `README.md`, раздел «Секреты (Bitwarden)» — в git их нет |

## 6. Порядок чтения (≈ 6–10 часов)

1. **(1–1,5 ч) Обзор:** `README.md`, `docs/DAILY-WORKFLOW.md`, `docs/FEATURES.md`.
   Что система умеет и как ей пользоваться.
2. **(1 ч) Структура:** этот файл, раздел про архитектуру в `system-plan.md`,
   затем `flake.nix` и `hosts/common.nix`.
3. **(2–3 ч) Простые модули, по одному:** `zoxide.nix` → `yazi.nix` →
   `direnv.nix` → `base.nix` → `podman.nix` → `shell.nix` → `mise.nix`. В
   каждом комментарии написано, *почему* так, и это главное, что стоит читать.
4. **(по необходимости) Сложное:** `agent-vm.nix` (сеть, файрвол, VM),
   `modules/home/hyprland.nix` (рабочий стол). Целиком читать не нужно, пока
   вы не меняете что-то в них.
5. **(1 ч) Практика**, см. следующий раздел.

Что можно пропустить: `modules/nixos/secure-boot-test/` (вендорная копия
чужого теста), `docs/superpowers/` (история решений) и `disko-luks-btrfs*.nix`,
пока вы не трогаете разметку диска.

## 7. Упражнения (безопасные)

Правила цикла — `CLAUDE.md`. Применять на хост (`switch`) начинайте только
после того, как привыкнете: сначала упражнения 1–3.

1. **Прочитать без правок.** Откройте `modules/home/zoxide.nix` и найдите на
   <https://search.nixos.org/options?channel=unstable&query=programs.zoxide> опцию
   `enableZshIntegration`. Убедитесь, что вы понимаете, откуда берётся
   `programs.zoxide`.
2. **Сломать и поймать.** Уберите `;` в конце любой строки в `zoxide.nix` и
   запустите `make check`. Прочитайте ошибку — она указывает файл и строку.
   Верните `;` (`git checkout -- modules/home/zoxide.nix`).
3. **Добавить пакет без применения.** В `modules/nixos/base.nix` добавьте
   в `environment.systemPackages` какую-нибудь утилиту (найти:
   `nix search nixpkgs ripgrep` или search.nixos.org), затем `make check` и
   `make dry HOST=$(hostname)`. `dry-build` ничего не применяет.
4. **Применить.** Когда уверены: `sudo nixos-rebuild switch --flake .#$(hostname)`.
   Если что-то пошло не так — `sudo nixos-rebuild switch --rollback` или
   прошлая версия в меню загрузки.
5. **Закоммитить** одной осмысленной правкой (git-гигиена — `CLAUDE.md`).

## 8. Словарь

| Термин | Что значит |
|---|---|
| деривация (derivation) | рецепт сборки одного пакета/файла |
| `/nix/store` | хранилище собранного, только для чтения; пути с хешем |
| поколение (generation) | сохранённая версия системы, на неё можно откатиться |
| `nixos-rebuild switch` | собрать конфиг и переключиться на него |
| `nixpkgs` | огромный каталог пакетов Nix, версия закреплена в `flake.lock` |
| опция | типизированная настройка, например `services.openssh.enable` |
| `mkDefault` / `mkForce` / `mkIf` | приоритет значения / условное включение |
| активация (activation) | скрипт, который home-manager выполняет при применении (`home.activation.*`) |
| overlay | способ подменить/добавить пакет в nixpkgs (здесь почти не используется) |

## 9. Где искать ответы дальше

- «Как сделать типовую вещь» — `docs/NIX-HOWTO.md`.
- «Почему так сделано» — комментарий в самом модуле, затем `docs/REFERENCE.md`.
- Язык: <https://nix.dev/tutorials/nix-language> (официальный краткий
  учебник, час-два).
- Опции NixOS и home-manager: <https://search.nixos.org/options>,
  <https://home-manager-options.extranix.com/>.
- Незнакомая ошибка при сборке — читайте до конца, она называет файл и
  строку (`CLAUDE.md`, «Если что-то не собирается»).
