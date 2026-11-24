# Доступ агента в VM к приватному GitLab БЕЗ выбора токена руками
# (SENTINEL-1406, 2026-11-24: у агента не было git fetch/push, `go mod` на
# приватных модулях падал на 401, CI он не видел). Токены -- токен группы
# (по умолчанию) и/или токены отдельных проектов; их создаёт человек в GitLab
# (роль Developer; scope api + read_repository + write_repository, `api` нужен
# для перезапуска джоб/пайплайнов), а кладёт в каталог секретов VM (он смонтирован
# только для чтения): <secretsDir>/gitlab/<любое имя>.token
#   строка 1: «<хост> <путь группы или проекта>», например «gitlab.acme.example team/app»
#   строка 2: сам токен
# Из репозитория адреса работодателя убраны намеренно (CLAUDE.md, «Локальные
# настройки вне git»): хост и пути живут ТОЛЬКО в файле токена на машине.
#
# Выбор токена -- по САМОМУ ДЛИННОМУ совпадению префикса пути: токен проекта
# перебивает токен группы, остальные проекты группы идут на групповой. Поэтому
# агенту не нужно ничего выбирать: git, Go (GOAUTH=git) и glab (обёртка по
# `git remote` текущего каталога) получают нужный токен сами.
#
# Почему не ~/.netrc: он привязан к ХОСТУ (один хост -- один токен), токен
# проекта и токен группы на одном хосте так не развести.
# Почему не `credential.helper store`/кэш: токены уже лежат в файлах, копия
# в ~/.git-credentials только размножила бы секрет по дискам VM.
{ writeShellApplication, symlinkJoin, glab, git, coreutils, gnused, secretsDir }:
let
  # Общая функция поиска: печатает токен для строки «хост/путь» или завершается
  # с кодом 1. Путь без .git и без ведущего «/».
  lookup = ''
    gl_dir=${secretsDir}/gitlab
    gl_lookup() {
      want="$1"
      best=""
      bestlen=-1
      for f in "$gl_dir"/*.token; do
        [ -r "$f" ] || continue
        read -r hp < "$f" || continue
        host=''${hp%% *}
        pfx=""
        case "$hp" in *" "*) pfx=''${hp#* } ;; esac
        pfx=''${pfx#/}; pfx=''${pfx%/}
        key="$host''${pfx:+/$pfx}"
        if [ -n "''${gl_broad:-}" ]; then
          # Режим «только хост»: самый ШИРОКИЙ (короткий) ключ этого хоста.
          [ "$host" = "$want" ] || continue
          if [ "$bestlen" -lt 0 ] || [ "''${#key}" -lt "$bestlen" ]; then best="$f"; bestlen=''${#key}; fi
          continue
        fi
        # Совпадение по границе компонента пути: «team/app» не должен
        # совпасть с «team/application». Побеждает самый длинный ключ.
        case "$want/" in "$key/"*) ;; *) continue ;; esac
        if [ "''${#key}" -gt "$bestlen" ]; then best="$f"; bestlen=''${#key}; fi
      done
      [ -n "$best" ] || return 1
      sed -n 2p "$best" | tr -d '[:space:]'
    }
  '';

  glToken = writeShellApplication {
    name = "gl-token";
    runtimeInputs = [ coreutils gnused ];
    text = ''
      # gl-token <хост>/<путь> -- токен для репозитория/группы (для curl к API:
      #   curl -H "PRIVATE-TOKEN: $(gl-token gitlab.acme.example/team/app)" ...)
      [ $# -eq 1 ] || { echo "usage: gl-token <host>/<group-or-project path>" >&2; exit 2; }
      ${lookup}
      arg=''${1%.git}
      gl_lookup "''${arg%/}" || { echo "gl-token: no token file for $1 in $gl_dir" >&2; exit 1; }
    '';
  };

  # Протокол git credential: на stdin строки key=value (protocol, host, path),
  # пустая строка -- конец. Отвечаем только на `get` и только для https.
  credentialHelper = writeShellApplication {
    name = "git-credential-agent-gitlab";
    runtimeInputs = [ coreutils gnused ];
    text = ''
      [ "''${1:-}" = get ] || exit 0
      protocol=""; host=""; path=""
      while IFS='=' read -r k v; do
        case "$k" in protocol) protocol=$v ;; host) host=$v ;; path) path=$v ;; esac
      done
      [ "$protocol" = https ] || exit 0
      ${lookup}
      path=''${path%.git}; path=''${path#/}
      # Без пути (useHttpPath не сработал) -- самый широкий токен хоста.
      if [ -z "$path" ]; then gl_broad=1; tok=$(gl_lookup "$host") || exit 0
      else tok=$(gl_lookup "$host/$path") || exit 0; fi
      # Имя пользователя для токенов GitLab любое непустое.
      printf 'username=oauth2\npassword=%s\n' "$tok"
    '';
  };

  # glab берёт хост и токен из окружения; в репозитории хост берём из
  # `git remote`, токен -- по пути. Явно заданный GITLAB_TOKEN не трогаем.
  glabWrapper = writeShellApplication {
    name = "glab";
    runtimeInputs = [ coreutils gnused git ];
    text = ''
      if [ -z "''${GITLAB_TOKEN:-}" ]; then
        ${lookup}
        # Remote не обязан зваться origin (в cpgofer он называется по хосту):
        # берём первый, чей хост есть среди токенов.
        for r in $(git remote 2>/dev/null); do
          url=$(git remote get-url "$r" 2>/dev/null || true)
          # https://host/path.git  и  git@host:path.git  ->  host/path
          case "$url" in
            https://*|http://*) hp=''${url#*://}; hp=''${hp#*@} ;;
            ssh://*) hp=''${url#*://}; hp=''${hp#*@} ;;
            *@*:*) hp=''${url#*@}; hp=''${hp/://} ;;
            *) continue ;;
          esac
          hp=''${hp%.git}
          if tok=$(gl_lookup "$hp"); then
            export GITLAB_TOKEN="$tok" GITLAB_HOST=''${hp%%/*}
            break
          fi
        done
      fi
      exec ${glab}/bin/glab "$@"
    '';
  };
in
symlinkJoin {
  name = "agent-gitlab";
  paths = [ glToken credentialHelper glabWrapper ];
  meta.description = "Per-project/group GitLab token selection for the agent VM (gl-token, git credential helper, glab wrapper)";
}
