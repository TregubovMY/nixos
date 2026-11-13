# Конфиг opencode для корпоративного шлюза LiteLLM (litellm.api.rnds.pro).
# Источник: ai-public/LOCAL.md, шаг 5 (репозиторий с инструкциями компании по
# доступу к ИИ); взят только блок provider, модели: только glm-5.2
# (просили 2026-11-09), новые добавлять из `/models` / /v1/models шлюза.
#
# Токена НЕТ в этом файле и нет в store Nix: opencode читает его при старте
# из обычного файла через свою подстановку `{file:...}` (документация
# "Config -> File references"), так что скрипт-обёртка и переменная окружения
# не нужны. Файл заполняется вручную из Bitwarden (README, «Секреты»):
#   mkdir -p -m 700 ~/.config/agent-secrets
#   (вставить токен) > ~/.config/agent-secrets/litellm-token ; chmod 600 на него
# Почему именно этот каталог: это ЕДИНСТВЕННЫЙ каталог секретов, который
# agent-vm монтирует в VM только для чтения по тому же пути (agent-vm.nix,
# secretsDir), поэтому один и тот же opencode.json работает и на хосте, и в
# VM. Секреты только для хоста держите в другом месте. Пока один токен на
# оба (просили 2026-11-09).
#
# Имя заголовка: шлюзу нужен `x-litellm-api-key`, а не обычный
# Authorization: Bearer (ai-public/LOCAL.md, "Если что-то не работает").
#
# Сам конфиг -- обычный JSON в репозитории, ./opencode/opencode.json
# (2026-11-13, просьба: «конфиги только на чтение и минифицированы»).
# ~/.config/opencode/opencode.json -- симлинк ПРЯМО на этот файл в checkout
# (mkOutOfStoreSymlink), а не на копию в /nix/store: правка на месте сразу
# видна opencode и попадает в git, switch не нужен. Цена: путь к checkout
# зашит (~/code/nixos -- туда кладёт репозиторий bin/install-host); в другом
# месте ссылка будет битой. Тот же файл берёт agent-vm (agent-vm.nix,
# /etc/opencode), но в VM -- копией на момент сборки: там правка доходит
# после switch и `agent-vm down && up`.
# Модели не перечисляются руками (2026-11-13): плагин opencode-plugin-litellm
# (https://github.com/yuseferi/opencode-litellm, npm; ставится заранее в
# ~/.npm-global -- mise.nix opencodeNpm / agent-vm.nix npmAgents, в
# opencode.json -- путь file:///home/max/... к нему, а не "пакет@latest":
# самоустановка в v2 занимает 20-40 с и рвётся короткими запусками) берёт их
# из `/v1/models` шлюза и
# через `/v1/model/info` отбрасывает не-чат модели (whisper). Заголовок
# x-litellm-api-key из provider.litellm.options.headers плагин использует и
# для своих запросов -- проверено: 25 моделей, glm-5.2 отвечает. Раньше здесь
# был ручной список (25 штук), который пришлось бы вести самим.
{ config, ... }:
{
  xdg.configFile."opencode/opencode.json".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/code/nixos/modules/home/opencode/opencode.json";
}
