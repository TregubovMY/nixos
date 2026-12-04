# nixos


Документы Software Factory находятся в `~/code/my/agent-toolkit/software-factory/`.
Моя NixOS-конфигурация (flake): зашифрованный диск (LUKS + btrfs), Secure
Boot, рабочий стол Hyprland + DankMaterialShell, home-manager, и microVM,
в которой работают AI-агенты.

| Документ | О чём |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | установка — в виртуалку и на машину, что сделать после |
| [docs/ONBOARDING.md](docs/ONBOARDING.md) | погружение с нуля: Nix за 10 минут, карта репозитория, порядок чтения, упражнения |
| [docs/NIX-HOWTO.md](docs/NIX-HOWTO.md) | базовое в Nix: добавить пакет/модуль/машину, обновить, откатить |
| [docs/DAILY-WORKFLOW.md](docs/DAILY-WORKFLOW.md) | как пользоваться день в день: редактор, файловый менеджер, горячие клавиши, растущий FAQ |
| [docs/AI-AGENTS.md](docs/AI-AGENTS.md) | работа с AI-агентами — прямо на машине и в VM |
| [docs/AGENT-VM.md](docs/AGENT-VM.md) | VM агентов — команды, конфиг, шпаргалка |
| [docs/REQUESTS.md](docs/REQUESTS.md) | журнал просьб и косяков: что просили, статус, где сделано — для переноса на другую машину |
| [docs/FEATURES.md](docs/FEATURES.md) | фишки системы — что повторить на другой машине/ОС, чтобы не потерять удобство |
| [docs/REFERENCE.md](docs/REFERENCE.md) | подробности и история решений по каждому компоненту |
| [system-plan.md](system-plan.md) | архитектура и почему так |
| [TODO.md](TODO.md) | что ещё не сделано или не проверено |
| [CLAUDE.md](CLAUDE.md) | правила для агента, работающего в этом репозитории |

## Устройство

```
flake.nix              входы (nixpkgs, home-manager, disko, lanzaboote, DMS, DankCalendar)
hosts/common.nix       всё общее для любой машины
hosts/<машина>/        configuration.nix (имя машины) + facter.json (её железо)
hosts/disk-config.nix  разметка диска (диск и размер swap задаются при установке)
modules/nixos/         системные модули: база, десктоп, Hyprland, Secure Boot, agent-vm…
modules/home/          пользовательские: shell, neovim, ghostty, Hyprland/DMS…
bin/                   install-host, ai
local.example/         заготовка локальных настроек (настоящие — вне git, см. ниже)
```

Машины: `mimir` (ноутбук). Новая — `bin/install-host <имя> <диск>`.

## Локальные настройки (вне git)

Всё, что относится к человеку и работодателю — имя и e-mail в git, адрес
корпоративного GitLab, DNS рабочего VPN, корпоративные CA, шлюз LLM, какие
папки монтировать в VM агентов, конфиг opencode — лежит **не в репозитории**,
а в `~/.config/nixos-local/` (копия — secure note в Bitwarden). Репозиторий
без них собирается у кого угодно: по умолчанию подключена пустая заготовка
`local.example/`.

```bash
mkdir -p ~/.config/nixos-local
cp local.example/default.nix ~/.config/nixos-local/   # удалить строку isExample, заполнить
make switch HOST=<имя>                                # Makefile сам подставит каталог
```

Собирать через `make` (`check`/`dry`/`switch`): голый `nixos-rebuild` соберёт
систему **без** локальных настроек и напечатает об этом предупреждение.
Секретов в каталоге быть не должно — он копируется в `/nix/store`. Как это
устроено — комментарий у `inputs.local` во `flake.nix`.

## Секреты (Bitwarden)

Для автоматической выдачи секретов в VM используется [Bitwarden Secrets Manager](docs/AGENT-VM.md#bitwarden-secrets-manager). Машинный токен лежит в защищённом файле на хосте. VM получает указанные в конфигурации секреты в `/run/agent-vm-secrets`.

Пароли, ключи, токены — не в git (sops-nix из плана выведен целиком, см.
`system-plan.md` §6): всё живёт в Bitwarden как secure note, на новой
машине копируется руками в нужный файл. Общий принцип один и тот же для
всего из списка ниже — заводить новый механизм под каждый следующий
случай не нужно.

| Что | Куда (secure note в Bitwarden) | Что сделать на машине |
|---|---|---|
| SSH-ключи и `~/.ssh/config` (Host-блоки, IdentityFile) | текст `~/.ssh/config` целиком + сами ключи | скопировать руками в `~/.ssh/`, `chmod 600` на приватные ключи |
| Прокси (Throne, VLESS-Reality) | конфиг-строка/QR | импорт в приложении Throne — `docs/INSTALL.md` п.4 |
| Токен LiteLLM (opencode, корпоративный шлюз) | `sk-...` от девопса | `mkdir -m 700 ~/.config/agent-secrets`, токен — в `~/.config/agent-secrets/litellm-token`, `chmod 600`. Папка видна в VM только на чтение — класть туда только то, что не жалко потерять при взломе VM |
| Локальные настройки (`default.nix`, `opencode.json`, `dms-session.json`) | текст файлов целиком | положить в `~/.config/nixos-local/` — раздел «Локальные настройки» выше. Не секрет, но не для git |
| Токен корпоративного GitLab (только `read_api`, `read_repository`) | PAT | `glab auth login --hostname <хост>` (хост по умолчанию — `GITLAB_HOST` в локальных настройках) |
| Токен GitHub (свой) | PAT или вход через браузер | `gh auth login` |
| **Агент в VM: свой GitHub и ssh** | отдельный ключ ed25519 и PAT аккаунта агента (не ваши) | ключ — в `~/.config/agent-secrets/ssh/id_ed25519` (`chmod 600`), токен — в `~/.config/agent-secrets/gh-token`, имя/e-mail агента — `git config -f ~/.config/agent-secrets/gitconfig user.name …` / `user.email …`; затем `agent-vm down && agent-vm up`. Подробно — `docs/AGENT-VM.md`, «Свой GitHub и ssh у агента» |
| GPG-ключ (подпись коммитов) | экспорт ключа | `gpg --import`, см. `system-plan.md` §6 |
| Логин в приватный docker-registry | `registry` + `username` + `password/token` | `docker login --compat-auth-file ~/.docker/config.json <registry>` и ввести логин/пароль из Bitwarden (`docker` уже алиас на `podman`, см. `modules/nixos/podman.nix`; `--compat-auth-file` пишет сразу в формате и по пути, которые ждёт `docker-compose`, а не в эфемерный `podman`-овский `auth.json` под `/run/user/…`, который чистится при каждом логауте/перезагрузке) |

Почему именно так, а не через `podman login` без флага — и общее решение
про sops-nix/Bitwarden — `system-plan.md` §6/§7, `docs/REFERENCE.md`.

## AI-агенты и VM

Claude Code (и доски kandev/dsh) работают изолированно от остальной машины
в microVM — **`docs/AI-AGENTS.md`** (вход), **`docs/AGENT-VM.md`**
(полная шпаргалка: команды, конфиг). Podman-песочница
`agent-sandbox` убрана 2026-11-02, лежит в ветке `agent-sandbox`.

## День в день

Горячие клавиши, навигация по файлам (`z`/`y`/редактор), версии языков,
docker-compose, растущий FAQ — **`docs/DAILY-WORKFLOW.md`**.
