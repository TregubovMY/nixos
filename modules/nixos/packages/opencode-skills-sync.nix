# opencode-skills-sync -- скилы Claude Code из плагинов -> каталог скилов opencode.
#
# Зачем (жалоба 2026-11-13: «скилы в kandev для opencode не видно»). opencode
# ищет скилы только в своих каталогах: ~/.config/opencode/skills/<имя>/SKILL.md,
# ~/.claude/skills/<имя>/SKILL.md, ~/.agents/skills и то же самое в проекте
# (документация opencode, "Agent Skills"). Скилы же, которыми пользуется Claude
# Code на этой машине, приходят из ПЛАГИНОВ и лежат глубже:
#   ~/.claude/plugins/synced/<id>/<плагин>/skills/<имя>/SKILL.md   (claude.ai)
#   ~/.claude/plugins/cache/<маркет>/<плагин>/<версия>/skills/<имя>/SKILL.md
# Плагины Claude opencode не читает вовсе, а в ~/.claude/skills лежит только
# служебный каталог `synced` без SKILL.md -- отсюда пустой список и на хосте,
# и в kandev (там opencode запускается как `opencode acp`).
#
# Что делает: копирует каждый такой каталог скила в
# ~/.config/opencode/skills/<имя>. Копия, а не симлинк: в agent-vm источник --
# монтирование только для чтения, а следует ли обход скилов opencode по
# симлинкам на каталоги, не проверено. Свои скилы пользователя не трогает:
# заменяются и удаляются только каталоги с файлом-маркером, который кладёт сам
# скрипт; при совпадении имени со своим скилом плагинный пропускается.
# Формат SKILL.md у Claude и opencode общий (frontmatter name/description).
# Вызывается: обёрткой `opencode` на хосте (modules/nixos/desktop-apps.nix) и
# службой при загрузке VM (modules/nixos/agent-vm.nix).
{ writeShellApplication, coreutils }:
writeShellApplication {
  name = "opencode-skills-sync";
  runtimeInputs = [ coreutils ];
  text = ''
    src="''${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins"
    dst="''${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills"
    marker=.from-claude-plugin
    [ -d "$src" ] || exit 0
    mkdir -p "$dst"

    # Убрать прошлые копии (скил могли удалить вместе с плагином).
    for d in "$dst"/*/; do
      [ -f "$d$marker" ] && rm -rf "''${d%/}"
    done

    shopt -s nullglob
    for skill in "$src"/synced/*/*/skills/*/ "$src"/cache/*/*/*/skills/*/; do
      [ -f "''${skill}SKILL.md" ] || continue
      name="$(basename "$skill")"
      # Своё (без маркера) или уже скопированное из другого плагина -- не трогаем.
      [ -e "$dst/$name" ] && continue
      cp -rL "$skill" "$dst/$name"
      chmod -R u+w "$dst/$name"
      : > "$dst/$name/$marker"
    done
  '';
}
