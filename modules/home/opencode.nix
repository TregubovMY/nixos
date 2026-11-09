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
{ ... }:
{
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    provider.litellm = {
      npm = "@ai-sdk/openai-compatible";
      name = "litellm";
      options = {
        baseURL = "https://litellm.api.rnds.pro";
        headers."x-litellm-api-key" = "{file:~/.config/agent-secrets/litellm-token}";
      };
      models."glm-5.2".name = "glm-5.2";
    };
    model = "litellm/glm-5.2";
  };
}
