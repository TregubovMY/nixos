# glab (CLI GitLab) по умолчанию ходит на gitlab.com и висит до таймаута,
# когда хост не задан (ai-public/local/gitlab.md). `glab config set -g host`
# записал бы ~/.config/glab-cli/config.yml -- тот самый файл, где после
# `glab auth login` лежит токен, поэтому он не может быть управляемым
# файлом. Вместо этого glab читает GITLAB_HOST (не секрет), поэтому
# задаётся здесь.
# Сам токен: PAT только на чтение (read_api + read_repository) со страницы
# https://br.rnds.pro/-/user_settings/personal_access_tokens, хранится в
# Bitwarden, вводится один раз: `glab auth login --hostname br.rnds.pro`.
{ ... }:
{
  home.sessionVariables.GITLAB_HOST = "br.rnds.pro";
}
