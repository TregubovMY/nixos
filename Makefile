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

.PHONY: check check-full dry vm switch disko-test

check:
	nix flake check --no-build

check-full:
	nix flake check -L

dry:
	nixos-rebuild dry-build --flake .#$(HOST)

vm:
	$(call with_proxy_if_up,nixos-rebuild build-vm --flake .#$(HOST))
	./result/bin/run-*-vm

switch:
	$(call with_proxy_if_up,nixos-rebuild switch --flake .#$(HOST))

disko-test:
	nix build .#checks.$(SYSTEM).disko-luks-btrfs -L

# Обновить хеш корпоративного бандла CA RNDSOFT по текущему файлу на сайте
# (modules/nixos/packages/rndsoft-ca.nix). Дальше -- `make switch`; сборка
# сама проверит, что корень и цепочка на месте.
RNDSOFT_CA_NIX := modules/nixos/packages/rndsoft-ca.nix
.PHONY: certs-update
certs-update:
	@url=$$(sed -n 's/^ *url = "\(.*bundle_ca.crt\)";/\1/p' $(RNDSOFT_CA_NIX)); \
	hash=$$(nix store prefetch-file --json "$$url" | sed -n 's/.*"hash":"\([^"]*\)".*/\1/p'); \
	[ -n "$$hash" ] || { echo "не удалось скачать $$url" >&2; exit 1; }; \
	sed -i "s|hash = \"sha256-[^\"]*\";|hash = \"$$hash\";|" $(RNDSOFT_CA_NIX); \
	echo "$$url -> $$hash"; git --no-pager diff --stat -- $(RNDSOFT_CA_NIX)

# Тест bin/ai с заглушками (секунды) -- тот же скрипт, что запускает
# flake-проверка `scripts`, без shellcheck.
.PHONY: test
test:
	bash tests/ai-test.sh
