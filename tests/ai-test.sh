#!/usr/bin/env bash
# Тесты bin/ai и bin/claude-sync с подставными `claude` и `agent-vm`, которые записывают, как их
# вызвали. Секунды, без VM: запускается flake-проверкой `scripts` и `make test`.
# (Тесты обёртки agent-sandbox живут в ветке `agent-sandbox`.)
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0 fail=0
t() { cur="$1"; }
expect() { if "$@"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL [$cur]: $*"; fi; }

mkdir -p "$tmp/bin" "$tmp/home"
cat >"$tmp/bin/claude" <<FAKE
#!$(command -v bash)
echo "host \$*" >>"$tmp/ai.log"
FAKE
cat >"$tmp/bin/opencode" <<FAKE
#!$(command -v bash)
echo "host-opencode \$*" >>"$tmp/ai.log"
FAKE
cat >"$tmp/bin/agent-vm" <<FAKE
#!$(command -v bash)
echo "vm \$*" >>"$tmp/ai.log"
FAKE
chmod +x "$tmp/bin/"*

ai() {
  rm -f "$tmp/ai.log"
  (cd "$tmp" && env -i PATH="$tmp/bin:$PATH" AI_CLAUDE="$tmp/bin/claude" AI_OPENCODE="$tmp/bin/opencode" HOME="$tmp/home" \
    bash "$repo_root/bin/ai" "$@") >/dev/null 2>&1 || true
}

t "ai: host by default, args passed verbatim"
ai --continue
expect grep -qx 'host --continue' "$tmp/ai.log"
ai -- --vm
expect grep -qx 'host --vm' "$tmp/ai.log"

t "ai --vm"
ai --vm -c
expect grep -qx 'vm claude -c' "$tmp/ai.log"

t "ai --opencode"
ai --opencode x
expect grep -qx 'host-opencode x' "$tmp/ai.log"
ai --opencode --vm y
expect grep -qx 'vm opencode y' "$tmp/ai.log"
ai --vm --opencode
expect grep -qx 'vm opencode' "$tmp/ai.log"

# claude-sync: база побеждает для своих ключей, чужие ключи остаются,
# исполняющие команды (hooks, statusLine) вычищаются; MCP сливается.
t "claude-sync"
cfg="$tmp/home/.claude"
mkdir -p "$cfg"
echo '{"model":"old","theme":"dark","hooks":{"x":1},"statusLine":{"command":"evil"}}' >"$cfg/settings.json"
echo '{"mcpServers":{"mine":{"command":"a"}},"userID":"u"}' >"$cfg/.claude.json"
echo '{"model":"new"}' >"$tmp/base.json"
echo '{"mcpServers":{"playwright":{"command":"p"}}}' >"$tmp/mcp.json"
(cd "$tmp" && env -i PATH="$PATH" HOME="$tmp/home" CLAUDE_BASE_SETTINGS="$tmp/base.json" CLAUDE_BASE_MCP="$tmp/mcp.json" \
  bash "$repo_root/bin/claude-sync") >/dev/null 2>&1
expect [ "$(jq -c . "$cfg/settings.json")" = '{"model":"new","theme":"dark"}' ]
expect [ "$(jq -c '.mcpServers | keys' "$cfg/.claude.json")" = '["mine","playwright"]' ]
expect [ "$(jq -r .userID "$cfg/.claude.json")" = u ]

echo "ai tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
