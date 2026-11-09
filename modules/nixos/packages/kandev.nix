# kandev (https://github.com/kdlbs/kandev, AGPL-3.0) -- канбан-доска агентов.
# Нет в nixpkgs. Упакован здесь, чтобы быть просто ещё одним инструментом
# внутри VM агентов (agent-vm.nix; раньше внутри agent-sandbox, теперь в ветке
# `agent-sandbox`), заменяя отдельный контейнер kandev-sandbox, в котором
# запускался Docker-образ апстрима.
#
# Источник: готовый npm-бандл рантайма апстрима @kdlbs/runtime-linux-x64,
# версия 0.98.0; хэш -- собственный `dist.integrity` реестра
# (https://registry.npmjs.org/@kdlbs/runtime-linux-x64/0.98.0). npm-обёртка
# `kandev` ничего не делает, кроме запуска <бандл>/bin/kandev с заданным
# KANDEV_BUNDLE_DIR, поэтому обёртка ниже делает именно это напрямую, без
# Node. Сборка из исходников потребовала бы Go 1.26 + Node 24 + pnpm и
# встраивает веб-интерфейс во время сборки -- запасной вариант, если этот
# бинарь перестанет устраивать.
#
# Все помощники bin/agentctl* остаются, включая darwin/arm64: kandev проверяет
# каждый платформенный помощник при старте (копирует их в исполнители) и
# отказывался запускаться, когда их урезали (ранний WIP).
#
# KANDEV_NO_BROWSER: никогда не пытаться открыть браузер изнутри песочницы.
# Для обновления: поднять версию, взять новый `dist.integrity` из реестра.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
}:

stdenv.mkDerivation rec {
  pname = "kandev";
  version = "0.98.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/@kdlbs/runtime-linux-x64/-/runtime-linux-x64-${version}.tgz";
    hash = "sha512-ajkxZm2EA0xJO0SvTkksKunu6PFkp6TxeCrt85EBwivm584ZS09nb0V8hbD12E0lZomla1f834Kj9y5h+mQo2g==";
  };

  # tarball'ы npm распаковываются в package/
  sourceRoot = "package";

  nativeBuildInputs = [ autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib ];

  dontBuild = true;
  dontStrip = true; # крупные бинарники Go; strip почти ничего не даёт
  # Помощники для darwin -- Mach-O, autoPatchelf не должен их трогать.
  autoPatchelfIgnoreMissingDeps = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/kandev $out/bin
    cp -r . $out/lib/kandev/
    makeWrapper $out/lib/kandev/bin/kandev $out/bin/kandev \
      --set KANDEV_BUNDLE_DIR $out/lib/kandev \
      --set-default KANDEV_NO_BROWSER 1
    runHook postInstall
  '';

  meta = {
    description = "Agent kanban board / orchestrator (prebuilt upstream runtime)";
    homepage = "https://github.com/kdlbs/kandev";
    license = lib.licenses.agpl3Only;
    platforms = [ "x86_64-linux" ];
    mainProgram = "kandev";
  };
}
