# Конфиг opencode (корпоративный шлюз LLM): берётся из ЛОКАЛЬНЫХ настроек, файл
# opencode.json рядом с default.nix (flake.nix, inputs.local). В git его нет
# (2026-11-13): в нём адрес шлюза организации и абсолютный путь плагина в
# домашнем каталоге конкретного человека. Нет файла -- opencode остаётся без
# управляемого конфига.
#
# Токена в файле НЕТ: opencode читает его при старте из обычного файла через
# свою подстановку `{file:~/.config/agent-secrets/litellm-token}` (документация
# "Config -> File references"). Каталог agent-secrets -- ЕДИНСТВЕННЫЙ каталог
# секретов, который agent-vm монтирует в VM (только для чтения, по тому же
# пути), поэтому один и тот же opencode.json работает и на хосте, и в VM.
#
# Модели не перечисляются руками: плагин opencode-plugin-litellm
# (https://github.com/yuseferi/opencode-litellm; ставится в ~/.npm-global --
# modules/home/mise.nix opencodeNpm / agent-vm.nix npmAgents, в opencode.json
# -- путь file://... к нему, а не "пакет@latest": самоустановка в v2 занимает
# 20-40 с и рвётся короткими запусками) берёт их из /v1/models шлюза.
#
# Два потребителя:
# - хост: ~/.config/opencode/opencode.json -- симлинк ПРЯМО на файл в
#   ~/.config/nixos-local (mkOutOfStoreSymlink, modules/home/opencode.nix):
#   правка на месте сразу видна opencode, switch не нужен;
# - agent-vm: копия из store на момент сборки (/etc/opencode), правка доходит
#   после switch и `agent-vm down && up`.
{ lib, localInput, ... }:
let
  file = localInput + "/opencode.json";
in
{
  # Версия плагина моделей закреплена (ревью 2026-11-15): это сторонний пакет
  # npm, который читает токен шлюза, а ставился он как `@latest` -- любая новая
  # публикация автора попадала бы на машину при первой установке или
  # `make agents-update`. Теперь ставится ровно эта версия и на хосте
  # (modules/home/mise.nix), и в VM (agent-vm.nix); при расхождении
  # переустанавливается. Обновить: посмотреть изменения в репозитории плагина,
  # поменять число здесь, `make switch` (VM: + `agent-vm down && agent-vm up`).
  options.opencode.litellmPluginVersion = lib.mkOption {
    type = lib.types.str;
    default = "1.10.0";
    description = "Pinned version of the opencode-plugin-litellm npm package (host and agent VM).";
  };

  options.opencode.configFile = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = if builtins.pathExists file then file else null;
    description = "opencode.json from the local settings directory (store copy); null when there is none.";
  };
}
