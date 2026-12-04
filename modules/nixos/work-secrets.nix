# Для хоста и VM используем один файл машинного токена. Хост читает
# root-файл через sudo, а VM получает секреты через штатную службу.
{ config, lib, options, pkgs, ... }:
let
  hasVm = options ? agentVm.secretsManager && config.agentVm.secretsManager != null;
  tokenFile = if hasVm then config.agentVm.secretsManager.tokenFile else "/etc/agent-vm/bws-token";
  # bws 2.1.0 ожидает строку в state_opt_out, а явный профиль
  # заменяет встроенные адреса облака: https://github.com/bitwarden/sdk-sm/issues/1224
  bwsConfig = pkgs.writeText "bws-work.toml" ''
    [profiles.default]
    server_api = "https://api.bitwarden.com"
    server_identity = "https://identity.bitwarden.com"
    state_opt_out = "true"
  '';

  authenticate = ''
    set +x
    if ! BWS_ACCESS_TOKEN=$(/run/wrappers/bin/sudo -- ${pkgs.coreutils}/bin/cat -- ${lib.escapeShellArg tokenFile}) ||
       [[ -z "$BWS_ACCESS_TOKEN" ]]; then
      echo "Could not read the configured Bitwarden machine token." >&2
      exit 1
    fi
    export BWS_ACCESS_TOKEN
    unset BWS_PROFILE
    export BWS_CONFIG_FILE=${bwsConfig}
  '';

  run = pkgs.writeShellApplication {
    name = "work-secrets-run";
    runtimeInputs = [ pkgs.bws pkgs.jq ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "Usage: bw-run command [args...]" >&2
        exit 2
      fi
      ${authenticate}

      # Машинная учётка admin-vm может называться иначе, чем её проект.
      # Выбираем проект только при однозначном ответе Bitwarden.
      projects=$(bws project list)
      if ! project=$(jq -er 'if length == 1 then .[0].id else empty end' <<< "$projects"); then
        echo "The machine account must have access to exactly one project." >&2
        exit 1
      fi
      printf -v command ' %q' "$@"
      exec bws run --project-id "$project" --shell ${lib.getExe pkgs.bash} -- \
        "unset BWS_ACCESS_TOKEN; exec --$command"
    '';
  };

  get = pkgs.writeShellApplication {
    name = "work-secrets-get";
    runtimeInputs = [ pkgs.bws pkgs.jq ];
    text = ''
      if [ "$#" -ne 1 ] || [[ -z "$1" ]]; then
        echo "Usage: bw-get SECRET_NAME | command" >&2
        exit 2
      fi
      if [ -t 1 ]; then
        echo "Pipe bw-get into the command that needs the secret." >&2
        exit 2
      fi
      ${authenticate}

      # Ищем точное имя среди доступных записей. Доступ к нескольким
      # проектам допустим, а одинаковые имена требуют уточнения в Bitwarden.
      id=$(bws secret list </dev/null | jq -er --arg name "$1" '
        map(select(.key == $name)) |
        if length == 1 then .[0].id
        elif length == 0 then error("No accessible secret named \($name)")
        else error("Multiple accessible secrets named \($name)")
        end
      ')
      bws secret get "$id" </dev/null | jq -erj '.value | strings'
    '';
  };

  copy = pkgs.writeShellApplication {
    name = "work-secrets-copy";
    runtimeInputs = [ get pkgs.wl-clipboard ];
    text = ''
      value=$(work-secrets-get "$@" && printf .)
      printf '%s' "''${value%.}" | wl-copy --paste-once
    '';
  };

in
{
  config = lib.mkMerge [
    {
      home-manager.users.${config.mainUser} = {
        home.packages = [ run get copy ];
        # Присваивание выполняется в текущем Zsh. Внешняя команда
        # может вывести значение в пайп, но не меняет переменные родителя.
        programs.zsh.initContent = ''
          bw-get() {
            emulate -L zsh
            unsetopt xtrace
            if (( $# == 1 )); then
              command work-secrets-get "$1"
              return
            fi
            if (( $# != 2 )) || [[ ! "$2" =~ '^[a-zA-Z_][a-zA-Z0-9_]*$' || "$2" == _bw_get_value ]]; then
              print -u2 'Usage: bw-get SECRET_NAME [VARIABLE]'
              return 2
            fi

            local _bw_get_value
            # Метка сохраняет завершающие переводы строки в секрете.
            _bw_get_value=$(command work-secrets-get "$1" && printf .) || return
            typeset -g -- "$2=''${_bw_get_value%.}"
          }
        '';
        programs.zsh.shellAliases = {
          bw-run = "work-secrets-run";
          bw-copy = "work-secrets-copy";
        } // lib.optionalAttrs hasVm {
          bw-vm = "/run/wrappers/bin/sudo -- ${lib.getExe' pkgs.systemd "systemctl"} start agent-vm-secrets.service";
        };
      };
    }

    # Служба использует настроенный tokenFile и список выдаваемых записей.
    (lib.mkIf hasVm {
      systemd.services.agent-vm-secrets.environment.BWS_CONFIG_FILE = toString bwsConfig;
    })
  ];
}
