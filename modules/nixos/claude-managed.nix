# Managed settings Claude Code на ХОСТЕ (/etc/claude-code/managed-settings.json).
#
# 1. Песочница Bash (2026-11-13, ревью: «deny-список -- не граница»).
#    На хосте агент работает с правами пользователя: `Read(~/.ssh/**)` в deny
#    закрывает только инструмент Read, а `python3 -c 'open(...)'` из allow
#    читает что угодно. Встроенная песочница Claude Code (bubblewrap) запускает
#    КАЖДУЮ команду Bash и её потомков в изоляции уровня ОС:
#    - запись -- только в рабочий каталог и перечисленные ниже кэши;
#    - чтение закрыто для ключей/секретов (denyRead);
#    - сеть -- через прокси песочницы со списком доменов; незнакомый домен
#      в режиме auto оценивает классификатор.
#    Документация: https://code.claude.com/docs/en/sandboxing.md
#    Что сознательно оставлено:
#    - allowUnsandboxedCommands по умолчанию (true): команда, которой
#      песочница мешает, может быть повторена вне её, но уже через обычные
#      правила разрешений (ask/deny/классификатор), а не молча;
#    - excludedCommands: git по ssh (в песочнице нет ssh и агента ключей) и
#      контейнеры (podman не работает внутри bubblewrap) -- идут мимо
#      песочницы по тем же правилам allow/ask из claude-code.nix;
#    - сокет демона nix разрешён: без него не работает ни `nix build`, ни
#      `nix flake check`.
#    ~/.npm-global и ~/.local/share/mise в allowWrite НЕТ намеренно: оттуда
#    берутся бинарники, которые потом запускает сам пользователь (обёртка
#    `claude` делает exec ~/.npm-global/bin/claude) -- запись туда была бы
#    выходом из песочницы.
#    Только хост: в VM граница -- гипервизор, песочница там не включается.
#
# 2. Хуки и MCP только из managed settings (ревью 2026-11-02, находка C1).
#    Появилось, когда ~/.claude был смонтирован в agent-vm на запись. С
#    2026-11-13 VM видит на запись только ~/.claude/projects (транскрипты), а
#    настройки/.claude.json у неё свои, так что подложить их из VM больше
#    нельзя; оба ключа оставлены как вторая линия (проектный
#    .claude/settings.json из папки, куда писал агент, -- тот же класс угрозы):
#    - allowManagedHooksOnly: выполняются только хуки из managed settings (их
#      нет), хуки пользователя/проекта/плагинов игнорируются;
#    - allowManagedMcpServersOnly + allowedMcpServers с ЕДИНСТВЕННЫМ сервером,
#      который регистрируем мы сами (playwright, claude-sync), сопоставляется
#      по его команде (`serverCommand`), а НЕ по имени: запись serverName -- не
#      средство безопасности, имена выбирает пользователь (здесь: агент).
#      Документация: https://code.claude.com/docs/en/managed-mcp.md
#
# allowManagedPermissionRulesOnly здесь НЕ задан намеренно: списки
# allow/ask/deny хоста живут в ~/.claude/settings.json (claude-code.nix) и
# перестали бы действовать. Не покрыто: транскрипты и память в
# ~/.claude/projects, общие с VM (поддельный транскрипт может направлять
# `claude --continue`) -- см. docs/AGENT-VM.md, «Риски».
{ pkgs, ... }:
let
  claudeCode = pkgs.callPackage ./packages/claude-code.nix { };
in
{
  # Песочнице на Linux нужны bubblewrap и socat в PATH (документация,
  # "Prerequisites"); путь к bwrap дополнительно закреплён ниже.
  environment.systemPackages = [ pkgs.bubblewrap pkgs.socat ];

  environment.etc."claude-code/managed-settings.json".text = builtins.toJSON {
    allowManagedHooksOnly = true;
    allowManagedMcpServersOnly = true;
    allowedMcpServers = [{ serverCommand = [ claudeCode.playwrightMcp ]; }];
    sandbox = {
      enabled = true;
      bwrapPath = "${pkgs.bubblewrap}/bin/bwrap";
      filesystem = {
        denyRead = [
          "~/.ssh"
          "~/.gnupg"
          "~/.config/agent-secrets"
          "~/.config/Bitwarden"
          "~/.bitwarden-ssh-agent.sock"
          "~/.config/Throne"
          "~/.config/glab-cli"
          "~/.config/gh"
          "~/.claude/.credentials.json"
          "~/.pki"
          "~/.mozilla"
          "~/.config/google-chrome"
        ];
        # Кэши инструментов сборки, без которых npm/go/cargo/bundler/nix не
        # работают вовсе. Несуществующие пути Linux-песочница пропускает.
        allowWrite = [
          "~/.cache"
          "~/.npm"
          "~/.bundle"
          "~/.cargo/registry"
          "~/.cargo/git"
          "~/go/pkg"
          "~/.local/state/nix"
        ];
      };
      network = {
        allowUnixSockets = [ "/nix/var/nix/daemon-socket/socket" ];
        allowedDomains = [
          "github.com"
          "*.github.com"
          "*.githubusercontent.com"
          "registry.npmjs.org"
          "cache.nixos.org"
          "channels.nixos.org"
          "rubygems.org"
          "index.rubygems.org"
          "proxy.golang.org"
          "sum.golang.org"
          "crates.io"
          "static.crates.io"
          "index.crates.io"
          "pypi.org"
          "files.pythonhosted.org"
        ];
      };
      excludedCommands = [
        "git push *" "git fetch *" "git pull *" "git clone *" "git ls-remote *"
        "podman *" "docker *" "docker-compose *"
      ];
    };
  };
}
