# Шорткаты для цикла разработки, описанного в CLAUDE.md ("Makefile-шорткаты
# (если есть/нужно завести)") -- простые и с очевидными именами, по
# собственному указанию того раздела. HOST выбирает, к какому
# nixosConfigurations.<HOST> относится цель, например:
#   make dry HOST=mimir
#
# dry/vm используют nixos-rebuild, которого нет в PATH в песочнице
# разработки, где этот репозиторий в основном и строился (см. CLAUDE.md) --
# эти две цели рассчитаны на настоящую машину NixOS, где nixos-rebuild
# стандартен.
SYSTEM := x86_64-linux

# Локальные настройки вне git (flake.nix, inputs.local): если каталог есть,
# каждая цель подставляет его вместо заготовки local.example. Голый
# `nixos-rebuild`/`nix flake check` без этого флага соберёт систему БЕЗ них
# (hosts/common.nix об этом предупреждает).
# Под `sudo make ...` HOME может оказаться /root -- тогда каталог ищется в доме
# того, кто вызвал sudo (иначе настройки молча не подставлялись бы).
LOCAL_HOME := $(if $(SUDO_USER),$(shell getent passwd $(SUDO_USER) | cut -d: -f6),$(HOME))
LOCAL ?= $(LOCAL_HOME)/.config/nixos-local
LOCAL_FLAGS := $(if $(wildcard $(LOCAL)/default.nix),--override-input local path:$(LOCAL))
AGENT_VM ?= $(LOCAL_HOME)/code/my/agent-vm
AGENT_VM_FLAGS := $(if $(wildcard $(AGENT_VM)/flake.nix),--override-input agent-vm path:$(AGENT_VM))
HOST_INPUT_FLAGS := $(LOCAL_FLAGS) $(AGENT_VM_FLAGS)

# Локальный смешанный слушатель SOCKS+HTTP у Throne (inbound_socks_port в его
# собственном ~/.config/Throne/config/throne.db) -- тот, который нужен
# некоторым пакетам на основе fetchurl, чтобы пройти геоблокировку по санкциям
# (download.jetbrains.com у RubyMine, см. docs/NIX-HOWTO.md "Собрать пакет,
# который блокируют без прокси"). Простая проба `/dev/tcp` (только bash,
# поэтому `bash -c` -- $(SHELL) в make по умолчанию на NixOS это dash, у
# которого её нет) на каждом запуске решает, передавать ли его через
# impure-env в NIX_CONFIG, вместо того чтобы либо зашить его включённым
# всегда (ломает каждую ДРУГУЮ загрузку с фиксированным выводом с
# connection-refused, когда Throne не запущен), либо требовать набирать его
# руками каждый раз (найдено вживую 2026-10-19, пользователь просил именно
# это вместо любой из крайностей).
# configurable-impure-env (ревью 2026-11-02): без этой экспериментальной
# возможности nix ИГНОРИРУЕТ impure-env ("Ignoring setting 'impure-env'
# because experimental feature ... is not enabled"), так что прокси никогда
# не применялся.
# Менять trusted-users в nix.conf, чтобы impure-env здесь применялся, не
# нужно: `root` уже входит в них по умолчанию самого Nix, а эти две цели и
# так запускаются через `sudo`.
PROXY_PORT := 2080
define with_proxy_if_up
	@if bash -c 'exec 3<>/dev/tcp/127.0.0.1/$(PROXY_PORT)' 2>/dev/null; then \
		echo "==> Throne proxy is up on 127.0.0.1:$(PROXY_PORT) -- routing fixed-output fetches (RubyMine etc.) through it"; \
		sudo env NIX_CONFIG="$$(printf 'extra-experimental-features = configurable-impure-env\nimpure-env = http_proxy=http://127.0.0.1:$(PROXY_PORT) https_proxy=http://127.0.0.1:$(PROXY_PORT)')" $(1); \
	else \
		echo "==> No proxy listening on 127.0.0.1:$(PROXY_PORT) -- building WITHOUT it (RubyMine and similar fetches may fail with 451)"; \
		sudo $(1); \
	fi
endef

.PHONY: check check-full dry vm switch disko-test agents-update

check:
	nix flake check --no-build $(HOST_INPUT_FLAGS)

check-full:
	nix flake check -L $(HOST_INPUT_FLAGS)

dry:
	nixos-rebuild dry-build --flake .#$(HOST) $(HOST_INPUT_FLAGS)

vm:
	$(call with_proxy_if_up,nixos-rebuild build-vm --flake .#$(HOST) $(HOST_INPUT_FLAGS))
	./result/bin/run-*-vm

switch:
	$(call with_proxy_if_up,nixos-rebuild switch --flake .#$(HOST) $(HOST_INPUT_FLAGS))

# Агенты из npm на ХОСТЕ (~/.npm-global): автообновление выключено
# (2026-11-13), обновляются только этой целью. В VM -- `agent-vm update`.
# Плагина opencode-plugin-litellm здесь нет намеренно: его версия закреплена
# (opencode.litellmPluginVersion в modules/nixos/opencode.nix), ставит её switch.
agents-update:
	mise exec node@lts -- npm install -g --prefix "$(HOME)/.npm-global" \
		@anthropic-ai/claude-code@latest @opencode/cli@latest

disko-test:
	nix build .#checks.$(SYSTEM).disko-luks-btrfs -L

# Обновить хеш корпоративного бандла CA по текущему файлу на сайте: правит
# corpCa.hash в ЛОКАЛЬНЫХ настройках ($(LOCAL)/default.nix; адрес берётся из
# corpCa.url там же). Дальше -- `make switch`; сборка сама проверит, что корень
# и цепочка на месте (modules/nixos/packages/corp-ca.nix).
.PHONY: certs-update
certs-update:
	@url=$$(sed -n 's/^ *url = "\(.*\)";.*/\1/p' $(LOCAL)/default.nix | head -n1); \
	[ -n "$$url" ] || { echo "в $(LOCAL)/default.nix нет corpCa.url" >&2; exit 1; }; \
	hash=$$(nix store prefetch-file --json "$$url" | sed -n 's/.*"hash":"\([^"]*\)".*/\1/p'); \
	[ -n "$$hash" ] || { echo "не удалось скачать $$url" >&2; exit 1; }; \
	sed -i "s|hash = \"sha256-[^\"]*\";|hash = \"$$hash\";|" $(LOCAL)/default.nix; \
	echo "$$url -> $$hash  (записано в $(LOCAL)/default.nix; обновить копию в Bitwarden)"

# Тест bin/ai с заглушками (секунды) -- тот же скрипт, что запускает
# flake-проверка `scripts`, без shellcheck.
.PHONY: test
test:
	bash tests/ai-test.sh

# Снять текущие настройки DMS, сделанные в его интерфейсе, в заготовки для
# новой машины (modules/home/hyprland.nix, dmsSeed):
# - настройки интерфейса -> modules/home/dms/settings.json (в git);
# - обои/ночной режим/погода -> $(LOCAL)/dms-session.json (вне git), без
#   истории лаунчера и прочего сиюминутного.
.PHONY: dms-save
dms-save:
	jq -S . "$(HOME)/.config/DankMaterialShell/settings.json" > modules/home/dms/settings.json
	@if [ -d "$(LOCAL)" ] && [ -f "$(HOME)/.local/state/DankMaterialShell/session.json" ]; then \
		jq -S '{configVersion, wallpaperPath, nightModeEnabled, nightModeTemperature, weatherLocation, weatherCoordinates, weatherHourlyDetailed} | with_entries(select(.value != null))' \
			"$(HOME)/.local/state/DankMaterialShell/session.json" > "$(LOCAL)/dms-session.json"; \
		echo "session -> $(LOCAL)/dms-session.json (обновить копию в Bitwarden)"; \
	fi
	@git --no-pager diff --stat -- modules/home/dms/settings.json
