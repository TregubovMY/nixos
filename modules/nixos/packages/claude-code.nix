# System policy data for native Claude Code on the host and in the guest.
{ pkgs }: {
  playwrightMcp = pkgs.writeShellScript "playwright-mcp-launcher" ''
    args=(--executable-path ${pkgs.chromium}/bin/chromium)
    if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -z "''${PLAYWRIGHT_MCP_HEADLESS:-}" ]; then
      export NIXOS_OZONE_WL=1
    else
      args+=(--headless)
    fi
    exec ${pkgs.playwright-mcp}/bin/playwright-mcp "''${args[@]}" "$@"
  '';

  permissions = {
    # Расширено 2026-10-30: на хосте подтверждения стоили больше времени, чем
    # защищали (по просьбе). allow = рутинная локальная работа: git,
    # затрагивающий только локальное состояние, инструменты контейнеров,
    # инструменты сборки/тестов/пакетов, сборки nix, не переключающие
    # систему, инспекция только для чтения. ask оставлен ТОЛЬКО для того, что
    # покидает машину или уничтожает незакоммиченную работу (push, reset
    # --hard, clean); deny (ниже) не менялся и побеждает всё, включая режим
    # bypass.
    allow = [
      "Bash(git add:*)" "Bash(git commit:*)" "Bash(git stash:*)"
      "Bash(git switch:*)" "Bash(git checkout:*)" "Bash(git branch:*)"
      "Bash(git merge:*)" "Bash(git rebase:*)" "Bash(git cherry-pick:*)"
      "Bash(git tag:*)" "Bash(git fetch:*)" "Bash(git pull:*)"
      "Bash(git worktree:*)" "Bash(git restore:*)" "Bash(git mv:*)" "Bash(git rm:*)"
      "Bash(openspec:*)"
      "Bash(nix build:*)" "Bash(nix flake check:*)" "Bash(nix eval:*)" "Bash(nix develop:*)"
      "Bash(nix shell:*)" "Bash(nix run:*)" "Bash(nix search:*)" "Bash(nix fmt:*)"
      "Bash(make:*)" "Bash(mise:*)" "Bash(just:*)"
      "Bash(npm:*)" "Bash(npx:*)" "Bash(pnpm:*)" "Bash(yarn:*)" "Bash(node:*)"
      "Bash(bundle:*)" "Bash(bin/rails:*)" "Bash(rspec:*)" "Bash(rubocop:*)"
      "Bash(go:*)" "Bash(cargo:*)" "Bash(python3:*)" "Bash(pytest:*)" "Bash(uv:*)"
      "Bash(shellcheck:*)" "Bash(jq:*)" "Bash(gh pr view:*)" "Bash(gh pr list:*)"
      "Bash(gh pr diff:*)" "Bash(gh run list:*)" "Bash(gh run view:*)" "Bash(gh issue view:*)"
      "Bash(journalctl:*)" "Bash(systemctl status:*)" "Bash(systemctl --user status:*)"
      "Bash(systemctl is-active:*)" "Bash(systemctl list-units:*)"
    ];
    # ask = разрешено только после подтверждения пользователем каждый раз
    # (deny > ask > allow).
    ask = [
      "Bash(git push:*)" "Bash(git reset --hard:*)" "Bash(git clean:*)"
      # Ревью 2026-11-02 (H4): docker/podman перенесены из allow в ask НА
      # ХОСТЕ. Тогда у хоста был rootful-сокет docker, а пользователь -- в его
      # группе: `docker run --privileged -v /:/host` давал root в обход запрета
      # на sudo/nixos-rebuild. С 2026-11-13 сокет rootless (podman.nix), root
      # через него не получить, но ask оставлен: эти команды идут МИМО
      # песочницы Bash (excludedCommands в claude-managed.nix), а контейнер с
      # `-v ~:/x` читает весь домашний каталог, включая то, что песочница
      # закрывает (denyRead). В VM они снова разрешены
      # (modules/nixos/agent-vm.nix: контейнеры — её назначение, а её граница —
      # гипервизор), и там они убраны из списка ask.
      "Bash(podman:*)" "Bash(docker:*)" "Bash(docker-compose:*)"
    ];
    deny = [
      "Read(~/.ssh/**)" "Read(./.env)" "Read(./.env.*)" "Read(./**/.env)" "Read(./**/.env.*)"
      "Read(./**/*.pem)" "Read(./**/*.key)" "Read(./secrets/**)"
      # Токены агентских сервисов (LiteLLM для opencode; README, «Секреты»).
      # Папка смонтирована в VM только на чтение, чтобы читал сам opencode,
      # а не агент. Это защита от СЛУЧАЙНОГО чтения (2026-11-09, выбран
      # вариант 1): Claude Code проверяет Read/Bash по этим правилам, но
      # `cat` через обходные пути (скрипт, `sh -c`, другой инструмент) и
      # сам opencode они не останавливают. Настоящая изоляция --
      # прокси на хосте, добавляющий заголовок (docs/AGENT-VM.md).
      "Read(~/.config/agent-secrets/**)"
      "Bash(cat ~/.config/agent-secrets:*)" "Bash(less ~/.config/agent-secrets:*)"
      "Bash(head ~/.config/agent-secrets:*)" "Bash(tail ~/.config/agent-secrets:*)"
      "Bash(grep:*agent-secrets*)" "Bash(cp ~/.config/agent-secrets:*)"
      "Edit(~/.claude/.credentials.json)"
      "Bash(git config --global:*)"
      "Bash(sudo:*)" "Bash(nixos-rebuild:*)"
      "Bash(rm -rf /:*)" "Bash(rm -rf ~:*)" "Bash(rm -rf $HOME:*)" "Bash(chmod -R 777:*)"
    ];
  };
}
