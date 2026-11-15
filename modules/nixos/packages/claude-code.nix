# Обёртка `claude`: всегда CLAUDE_CONFIG_DIR=~/.claude, перед каждым запуском
# вливает базовые настройки и MCP (bin/claude-sync), затем запускает
# npm-установку Claude Code (обновляется руками: make agents-update), а если её нет -- пакет Nix.
#
# Обёртка ЗАМЕНЯЕТ обычный claude-code в PATH, а не стоит рядом с ним: каждый
# запускатель (шелл, бинд Hyprland, IDE, оркестратор внутри agent-vm) должен
# получать одни и те же базовые настройки, а алиас шелла покрыл бы только
# интерактивный zsh. claude-code берётся из аргумента `claudeCode`, чтобы VM и
# хост оборачивали один и тот же store-путь.
#
# До 2026-11-12 здесь было переключение нескольких аккаунтов (claude-use,
# правила путь->аккаунт); убрано по решению пользователя, код -- в ветке
# `claude-accounts`.
{ pkgs, claudeCode ? pkgs.claude-code }:
let
  # Общие настройки и для хоста, и для VM: вливаются в ~/.claude/settings.json
  # перед каждым запуском (claude-sync; эти ключи побеждают, остальные ключи
  # файла остаются). Декларативно намеренно: одно место в git вместо ручной
  # правки settings.json.
  # - attribution: пустые строки убирают трейлер "Co-Authored-By: Claude" и
  #   подпись в PR; никакого URL сессии в коммитах (запрошено 2026-10-20).
  # - model: Sonnet 5.5 по умолчанию.
  # - permissions.defaultMode "auto": режим auto (классификатор одобряет
  #   рутинные действия, спрашивает о рискованных) вместо запроса по каждому.
  # Браузер для агента (playwright MCP), регистрируется в ~/.claude/.claude.json
  # через claude-sync (CLAUDE_BASE_MCP). Одинаково на хосте и в VM:
  # - Chromium из nixpkgs (сборка, совместимая с NixOS), а не собственная
  #   загрузка Playwright;
  # - headless, если нет сессии Wayland (Hyprland хоста) -> видимое окно;
  #   PLAYWRIGHT_MCP_HEADLESS=1 принудительно включает headless и тогда.
  #   (agent-sandbox, теперь в ветке `agent-sandbox`, ещё и передавала
  #   --no-sandbox внутри своего контейнера podman.)
  playwrightMcp = pkgs.writeShellScript "playwright-mcp-launcher" ''
    args=(--executable-path ${pkgs.chromium}/bin/chromium)
    if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -z "''${PLAYWRIGHT_MCP_HEADLESS:-}" ]; then
      export NIXOS_OZONE_WL=1
    else
      args+=(--headless)
    fi
    exec ${pkgs.playwright-mcp}/bin/playwright-mcp "''${args[@]}" "$@"
  '';
  baseMcp = pkgs.writeText "claude-base-mcp.json" (builtins.toJSON {
    mcpServers.playwright = {
      type = "stdio";
      command = "${playwrightMcp}";
      args = [ ];
    };
  });

  # Списки разрешений базовых настроек. Также экспортируются (passthru ниже),
  # чтобы VM агентов могла собрать из того же источника собственный, более
  # широкий набор, а не копию, которая разъезжается (modules/nixos/agent-vm.nix).
  permissions = {
    defaultMode = "auto";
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

  baseSettings = pkgs.writeText "claude-base-settings.json" (builtins.toJSON {
    attribution = {
      commit = "";
      pr = "";
      sessionUrl = false;
    };
    model = "claude-sonnet-5-5";
    # Автообновление ВЫКЛЮЧЕНО (2026-11-13, решение пользователя: «сам
    # обновлю»): установка npm в ~/.npm-global больше не обновляет себя в фоне
    # (DISABLE_AUTOUPDATER ниже, в env). Обновить руками:
    #   хост: make agents-update      VM: agent-vm update
    # Разрешения (2026-10-21). На хосте это защита от случайностей, а НЕ
    # граница (ревью 2026-11-13): deny на чтение ~/.ssh обходится одной строкой
    # на python/node, которые в allow. Настоящая граница на хосте -- песочница
    # Bash (sandbox в modules/nixos/claude-managed.nix), а для недоверенного --
    # VM (`ai --vm`). В VM
    # агентов их заменяют её собственные managed settings (agent-vm.nix).
    # Действуют в КАЖДОМ режиме, включая bypass (deny всегда побеждает).
    # allow = только универсальные локальные операции git (команды только
    # для чтения правил не требуют, инструменты языков принадлежат
    # .claude/settings.json проекта; остальное идёт через режим auto);
    # deny = то, чего агент не должен делать никогда; ask = публикация и
    # разрушающие/контейнерные команды, только после подтверждения
    # пользователем.
    # Массивы заменяются, а не сливаются, claude-sync: этот список
    # побеждает собственные permissions.allow/deny из settings.json.
    inherit permissions;
    # Диета токенов (2026-10-20, анализ транскриптов сессий): окно в 1M
    # означает, что автосжатие срабатывает только около 967K, поэтому сессии
    # вырастали до 400-960K, и каждый вызов перечитывал всё это. Вместо
    # этого сжимать около 370K; убрать то, что грузится в каждый запрос и
    # никогда не используется (скиллы, синхронизируемые с claude.ai,
    # коннекторы, инструмент Artifact, редко используемые встроенные скиллы).
    # Поднято с 400K до 500K по просьбе (2026-11-02). Переменная окружения
    # побеждает /autocompact и autoCompactWindow, так что менять нужно ИМЕННО
    # здесь
    # (https://code.claude.com/docs/en/model-config.md#set-the-auto-compact-window).
    env.CLAUDE_CODE_AUTO_COMPACT_WINDOW = "500000";
    env.DISABLE_AUTOUPDATER = "1";
    syncClaudeAiSkills = false;
    disableClaudeAiConnectors = true;
    enableArtifact = false;
    skillOverrides = {
      artifact-design = "off";
      artifact-diagramming = "off";
      artifact-capabilities = "off";
      dataviz = "off";
      keybindings-help = "off";
      fewer-permission-prompts = "off";
      loop = "off";
      plugin-authoring = "off";
      schedule = "user-invocable-only";
      claude-in-chrome = "user-invocable-only";
      code-review = "user-invocable-only";
      simplify = "user-invocable-only";
      security-review = "user-invocable-only";
      init = "user-invocable-only";
      run = "user-invocable-only";
      claude-api = "user-invocable-only";
    };
  });
in
pkgs.runCommand "claude-code-wrapped" { passthru = { inherit permissions; playwrightMcp = "${playwrightMcp}"; }; } ''
  mkdir -p $out/bin
  install -m755 ${../../../bin/claude-sync} $out/bin/claude-sync
  install -m755 ${../../../bin/ai} $out/bin/ai
  patchShebangs $out/bin

  cat > $out/bin/claude <<'EOF'
  #!${pkgs.bash}/bin/bash
  # Уважает уже заданный CLAUDE_CONFIG_DIR (ручное переопределение), иначе ~/.claude.
  export CLAUDE_CONFIG_DIR="''${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  CLAUDE_BASE_SETTINGS=@base@ CLAUDE_BASE_MCP=@mcp@ PATH=@jq@/bin:$PATH @out@/bin/claude-sync "$CLAUDE_CONFIG_DIR" || true
  # Установка npm ($NPM_CONFIG_PREFIX или ~/.npm-global, доступна на запись ->
  # обновление -- make agents-update / agent-vm update) побеждает неизменяемый бинарь из store Nix;
  # если её нет -- берётся бинарь Nix.
  npm_claude="''${NPM_CONFIG_PREFIX:-$HOME/.npm-global}/bin/claude"
  if [ -x "$npm_claude" ]; then exec "$npm_claude" "$@"; fi
  exec @claude@ "$@"
  EOF
  substituteInPlace $out/bin/claude \
    --replace-fail @out@ $out \
    --replace-fail @claude@ ${claudeCode}/bin/claude \
    --replace-fail @base@ ${baseSettings} \
    --replace-fail @mcp@ ${baseMcp} \
    --replace-fail @jq@ ${pkgs.jq}
  chmod +x $out/bin/claude
''
