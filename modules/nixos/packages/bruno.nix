# Bruno (https://github.com/usebruno/bruno, MIT) -- клиент API.
# nixpkgs поставляет 4.0.0, который отвергает более новые коллекции с "The
# collection is not valid (neither bruno.json nor opencollection.yml found)":
# поддержка opencollection.yml появилась в более позднем релизе апстрима.
# Отсюда здесь самый свежий релиз апстрима (2026-10-19: v4.2.1).
#
# Источник: официальный AppImage x86_64 апстрима с GitHub Releases
# (https://github.com/usebruno/bruno/releases/tag/v4.2.1). Сборка из
# исходников отвергнута: это монорепозиторий npm на Electron (nixpkgs собирает
# его через buildNpmPackage с поддерживаемым вручную npmDepsHash), куда
# тяжелее, чем обернуть готовый релиз; запасной вариант, если AppImage
# перестанет работать.
# Для обновления: поднять версию, взять новый хэш командой
#   nix store prefetch-file <URL AppImage>
{ lib, appimageTools, fetchurl }:

let
  pname = "bruno";
  version = "4.2.1";
  src = fetchurl {
    url = "https://github.com/usebruno/bruno/releases/download/v${version}/bruno_${version}_x86_64_linux.AppImage";
    hash = "sha256-9rd9wyLdV7lTeBWJpEaIcjzzwGo1E8XDTQd8111kqUE=";
  };

  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  # wrapType2 ставит только bin/bruno; без файла .desktop поиск лаунчера
  # (меню приложений) не находит приложение. Запись и иконки берутся из
  # распакованного AppImage; его Exec (`AppRun --no-sandbox`) заменяется
  # обёрткой, которая уже работает внутри bwrap/FHS.
  extraInstallCommands = ''
    install -Dm444 ${contents}/bruno.desktop $out/share/applications/bruno.desktop
    substituteInPlace $out/share/applications/bruno.desktop \
      --replace-fail 'Exec=AppRun --no-sandbox %U' 'Exec=bruno --no-sandbox %U'
    cp -r ${contents}/usr/share/icons $out/share/icons
  '';

  meta = {
    description = "API client (latest upstream AppImage)";
    homepage = "https://www.usebruno.com";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "bruno";
  };
}
