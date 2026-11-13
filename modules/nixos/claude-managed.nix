# Managed settings Claude Code на ХОСТЕ (/etc/claude-code/managed-settings.json).
#
# Зачем (ревью 2026-11-02, находка C1): ~/.claude смонтирован на запись в
# agent-vm (modules/nixos/agent-vm.nix), чтобы сессии и логин были общими. settings.json/CLAUDE.md там смонтированы bind'ом только
# для чтения, но root в VM может это отменить, а .claude.json остаётся
# доступным на запись -- всё подложенное прочтёт СЛЕДУЮЩИЙ `claude`, запущенный
# на хосте, вне VM. Два ключа, которые запускают код:
# - hooks: shell-команды на SessionStart и т.п.
#   -> allowManagedHooksOnly = true: выполняются только хуки из managed settings
#   (их нет), так что хуки пользователя/проекта/плагинов игнорируются.
# - mcpServers (в .claude.json): stdio-сервер MCP -- это команда для запуска.
#   -> allowManagedMcpServersOnly + allowedMcpServers с ЕДИНСТВЕННЫМ сервером,
#   который регистрируем мы сами (playwright, claude-sync), сопоставляется
#   по его команде (`serverCommand`), а НЕ по имени: в документации прямо
#   сказано, что запись serverName -- не средство безопасности, имена выбирает
#   пользователь (здесь: агент).
#   Документация: https://code.claude.com/docs/en/managed-mcp.md
# Остальные ключи, запускающие команды (statusLine, apiKeyHelper, ...), сам
# `claude-sync` вычищает из ~/.claude/settings.json (bin/claude-sync).
#
# allowManagedPermissionRulesOnly здесь НЕ задан намеренно: списки
# allow/ask/deny хоста живут в ~/.claude/settings.json (claude-code.nix) и
# перестали бы действовать. Этим файлом не покрыто: транскрипты в
# ~/.claude/projects (поддельный транскрипт может направлять `claude --continue`)
# -- см. docs/AGENT-VM.md.
#
# Действует для Claude Code, запущенного на хосте. У VM свой /etc и свой
# managed-settings.json (agent-vm.nix).
{ pkgs, ... }:
let
  claudeCode = pkgs.callPackage ./packages/claude-code.nix { };
in
{
  environment.etc."claude-code/managed-settings.json".text = builtins.toJSON {
    allowManagedHooksOnly = true;
    allowManagedMcpServersOnly = true;
    allowedMcpServers = [{ serverCommand = [ claudeCode.playwrightMcp ]; }];
  };
}
