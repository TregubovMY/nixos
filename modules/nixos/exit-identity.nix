# Правдоподобность прокси: таймзона exit-ноды для ОПРЕДЕЛЁННЫХ программ.
# Запрошено 2026-11-10. Системная таймзона хоста остаётся Europe/Moscow
# (hosts/common.nix) -- это настройка машины, а не браузера. Сайт же видит
# IP из Финляндии (ipinfo.io/ipwho.is: NetCrafters OU, Helsinki, Europe/
# Helsinki -- не Афины, как предполагалось) и сверяет его с
# Intl.DateTimeFormat().resolvedOptions().timeZone и Date().getTimezoneOffset():
# расхождение "IP в Хельсинки, часы в Москве" -- классический признак прокси.
#
# Почему TZ в обёртке, а не в окружении сессии: так время меняется только у
# перечисленных программ (Firefox, Chrome), а терминал, календарь, трекер
# времени и остальное продолжают жить по московскому.
#
# Почему symlinkJoin + hiPrio, а не правка пакета: programs.firefox
# собирает finalPackage через cfg.package.override, симлинк-обёртка поверх
# готового пакета ничего в модуле не ломает. hiPrio заставляет нашу копию
# bin/firefox победить оригинал при сборке /run/current-system/sw.
#
# Чтобы добавить программу в набор -- один вызов withTZ ниже.
{ config, lib, pkgs, ... }:
let
  cfg = config.exitIdentity;

  # Обёртка: копия пакета, где bin/<exe> запускается с TZ=<зона>.
  # .desktop-файлы перекопируются с подменой store-пути оригинала на путь
  # обёртки: у Chrome в Exec= стоит абсолютный путь (минует PATH и, значит,
  # нашу обёртку); у Firefox Exec=firefox идёт по PATH, подмена безвредна.
  withTZ = pkg: exe: lib.hiPrio (pkgs.symlinkJoin {
    name = "${pkg.name}-tz";
    paths = [ pkg ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/${exe} --set TZ ${lib.escapeShellArg cfg.timezone}
      for f in $out/share/applications/*.desktop; do
        [ -e "$f" ] || continue
        cp --remove-destination "$(readlink -f "$f")" "$f"
        substituteInPlace "$f" --replace-quiet "${pkg}" "$out"
      done
    '';
  });
in
{
  options.exitIdentity = {
    timezone = lib.mkOption {
      type = lib.types.str;
      default = "Europe/Helsinki";
      description = "IANA-зона страны exit-ноды прокси; ставится как TZ только Firefox и Chrome.";
    };
  };

  config = {
    environment.systemPackages =
      [ (withTZ pkgs.google-chrome "google-chrome-stable") ]
      ++ lib.optional config.programs.firefox.enable
        (withTZ config.programs.firefox.finalPackage "firefox");
  };
}
