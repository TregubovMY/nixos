# mise -- менеджер версий для ruby/node и прочего, версии берутся из
# .tool-versions каждого проекта, а не зашиты здесь (system-plan.md §5.3) --
# VM агентов монтирует его установки только для чтения (agentVm.miseInstalls).
{ pkgs, lib, osConfig, ... }:
let
  # Бэкенд ruby-build у mise компилирует закреплённые Ruby из исходников
  # (предкомпилированные бинарники он поставляет только для node/python/go,
  # не для ruby) -- на NixOS для этого нужны инструментарий сборки и
  # заголовки библиотек, которых просто нет в обычном интерактивном PATH
  # вне nix-shell (нет FHS /usr/include).
  # Воспроизведено вживую 2026-10-18 (`mise install ruby@2.5.1` для старого,
  # EOL Ruby, реально нужного пользователю): упало на `make -j 12` с
  # "make: command not found" -- `which make autoconf bison pkg-config
  # m4` были пустыми на этом хосте, хотя `gcc` случайно уже был в PATH
  # (притянут попутно modules/home/neovim.nix для treesitter, на что этот
  # модуль полагаться не должен).
  #
  # Это ровно та же проблема, которую бывшая agent-sandbox (ветка
  # `agent-sandbox`, packages/agent-sandbox.nix) решала для своего
  # ruby-build -- список и обоснование скопированы оттуда (рекомендуемое
  # окружение сборки с вики ruby-build,
  # https://github.com/rbenv/ruby-build/wiki#suggested-build-environment,
  # без OpenSSL: ruby-build сам подтягивает и собирает свой OpenSSL из
  # исходников, подтверждено снова в этом же воспроизведении -- он скачал и
  # попытался собрать openssl-1.1.1w). Объявлено здесь полностью, а не
  # предположено из других модулей/системных пакетов, даже там, где что-то
  # (gcc, patch, perl) уже случайно присутствует иным путём -- этот модуль
  # не должен молча зависеть от neovim.nix или системных пакетов в том, что
  # нужно ему самому; дубли записей в home.packages безвредны, nix
  # дедуплицирует одинаковые store-пути.
  rubyBuildToolchain = with pkgs; [
    gcc
    gnumake
    pkg-config
    autoconf
    bison
    patch
    gnum4
    perl
  ];
  # Простые имена пакетов подтягивают только вывод по умолчанию ("out") --
  # разделяемую библиотеку, без заголовков. nixpkgs выносит заголовки/файлы
  # pkg-config в отдельный вывод "dev" для них (так же, как в бывшей
  # agent-sandbox, подтверждено через `nix eval .#legacyPackages.x86_64-linux.<pkg>.outputs`).
  # ./configure самого Ruby линкуется с readline/libyaml(Psych)/
  # libffi(fiddle)/gdbm/ncurses и нуждается в их заголовках при компиляции.
  # У libxcrypt нет отдельного вывода "dev" (заголовки уже идут в "out").
  # libpq -- для гема pg (`bundle install` падал на extconf: "pg_config not
  # found", "libpq-fe.h: No such file"; воспроизведено 2026-11-09 на
  # Rails-проекте). Системный `postgresql` (modules/nixos/base.nix) даёт
  # только клиент psql, без заголовков и pg_config. pg ищет libpq через
  # pkg-config (libpq.pc из вывода "dev"), его подхватывает PKG_CONFIG_PATH ниже.
  rubyBuildLibs = with pkgs; [ zlib readline libyaml libffi gdbm ncurses libpq ];
in
{
  # Gems ставятся в mise Ruby как обычно (один общий каталог на версию
  # Ruby, а не на проект); VM агентов видит их только для чтения через
  # смонтированные установки mise (agentVm.miseInstalls).
  # НЕ используем programs.mise.globalConfig: он делает симлинк
  # ~/.config/mise/config.toml средствами home-manager в /nix/store, только
  # для чтения -- любой последующий `mise use -g`/`mise install -g` (включая
  # собственный bootstrap этого модуля ниже) пытается писать В этот же файл и
  # падает с "Read-only file system" (сообщено вживую 2026-10-19,
  # `mise use -g go@1.26.9`, затем воспроизведено самим bootstrap'ом при
  # следующем switch). Сначала пробовали перенаправить записи настройкой
  # `write_targets` (её описывает mise.jdx.dev/configuration.html) --
  # оказалось, что в установленном mise 2026.10.3 её вовсе нет
  # ("unknown field in ~/.config/mise/config.toml: settings.write_targets",
  # а потом всё равно та же ошибка Read-only, потому что настоящая запись
  # всё равно попадала в файл под управлением Nix) -- устаревшее/относящееся
  # к будущей версии утверждение документации, не сверенное с настоящим
  # бинарём перед использованием; не повторять эту ошибку здесь. Простейшее
  # корректное исправление: вообще не управлять config.toml через
  # Nix/home-manager, чтобы mise целиком владел этим файлом, а и `mise use -g`,
  # и bootstrap самого модуля писали в обычный, ничем не примечательный
  # доступный на запись файл -- без раздвоения, без второго файла, без
  # приоритетов, о которых надо рассуждать.
  programs.mise = {
    enable = true;
    enableZshIntegration = true;
  };

  # mise по умолчанию ставит `all_compile` (его настройка «всегда собирать
  # из исходников вместо скачивания предкомпилированного бинарника
  # апстрима») в true именно на NixOS/Alpine (mise.jdx.dev/configuration/
  # settings.html -- там это названо устаревшим поведением, mise
  # 2027.8.0 уберёт этот особый случай) -- по-видимому, потому что на
  # обычном NixOS скачанный предкомпилированный бинарь просто не
  # запускается (нет /lib64/ld-linux-x86-64.so.2). Здесь это уже не так:
  # modules/nixos/nix-ld.nix уже делает предкомпилированные динамически
  # слинкованные бинари запускаемыми на уровне всей системы. Поэтому
  # особый случай mise для NixOS теперь активно вредит -- по умолчанию
  # он шёл на медленную компиляцию из исходников (требуя вручную
  # объявленного инструментария сборки на каждый язык, см. rubyBuildToolchain
  # ниже), когда обычный скачанный бинарь просто заработал бы.
  # Воспроизведено вживую 2026-10-18: `mise install node@24.3.0` и
  # `mise install python@3.14` оба падали в сборку из исходников и
  # спотыкались о отсутствующие инструменты сборки (python/make нет в PATH)
  # до того, как это обнаружили.
  # Ruby НЕ остаётся в стороне (поправлено 2026-11-06): у нового mise есть
  # путь с предкомпилированным Ruby, поэтому ниже задан MISE_RUBY_COMPILE=true,
  # чтобы Ruby по-прежнему компилировался из исходников -- см. комментарий
  # там.
  #
  # Задаётся через переменную окружения, а не через globalConfig.settings
  # (см. выше, это замена ему) -- подтверждено вживую, `MISE_ALL_COMPILE=false mise
  # settings get all_compile` сообщает `false`, так что эта одна настройка
  # вообще не нуждается в файле конфигурации.

  home.packages = rubyBuildToolchain ++ map (p: p.dev) rubyBuildLibs ++ [
    pkgs.libxcrypt
  ];

  # Один раз глобально поставить go/node/python, чтобы на свежей установке
  # они были сразу, а не требовали сначала `mise use -g` вручную (просили
  # вживую 2026-10-19). «Stable» здесь: алиас "lts" у node (его настоящий
  # смысл «стабильной» -- ветка @latest на переднем крае это другая, более
  # быстро меняющаяся вещь именно для node); у go/python такого разделения
  # нет, @latest И ЕСТЬ их стабильный релиз. Пишет в теперь обычный
  # ~/.config/mise/config.toml (подтверждено вживую: `mise use` разрешает и
  # ставит, но записывает в TOML сами строки-алиасы, а не разрешённую
  # версию -- так что остаётся "lts"/"latest", следуя за апстримом, а не
  # замороженной на точную сегодняшнюю версию).
  #
  # По-прежнему entryAfter "linkGeneration", хотя config.toml в ЭТОМ
  # поколении больше не файл под управлением home-manager: на машине, где
  # это нашли, он всё ещё ЕСТЬ таковой из предыдущего (сломанного)
  # поколения -- cleanOldGen (часть шага DAG "linkGeneration", подтверждено
  # в настоящем сгенерированном скрипте: он вызывает cleanOldGen, затем
  # linkNewGen) -- то, что на деле убирает этот устаревший симлинк.
  # Проверка существования файла раньше (например на "writeBoundary", который
  # выполняется до "linkGeneration") увидела бы ещё не убранный старый
  # симлинк, пропустила бы bootstrap и не оставила бы config.toml вовсе,
  # когда очистка позже в том же запуске догонит.
  #
  # Защищено существованием самого файла -- та же дисциплина идемпотентности,
  # что у codeDirs в shell.nix: выполняется один раз за всё время, так что
  # никогда не воюет с версией, позже изменённой вручную через `mise use -g`.
  # Пакеты, которые mise ставит в КАЖДЫЙ новый Python (`default_packages_file`,
  # по умолчанию ~/.default-python-packages, формат requirements.txt):
  # https://mise.jdx.dev/lang/python.html#default-python-packages
  # PyYAML (2026-11-12): агенты регулярно парсят YAML через
  # `python3 -c 'import yaml'`, а в голом Python его нет. В Python, уже
  # установленные до появления файла, ставится один раз руками:
  # `for p in ~/.local/share/mise/installs/python/*/bin/python3; do $p -m pip install pyyaml; done`.
  # Agent-VM видит те же установки (только чтение), так что yaml есть и там.
  home.file.".default-python-packages".text = ''
    pyyaml
  '';

  home.activation.miseGlobalTools = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ ! -e "$HOME/.config/mise/config.toml" ]; then
      run ${pkgs.mise}/bin/mise use --global -y node@lts go@latest python@latest
    fi
  '';

  # Claude Code из npm (2026-10-21): пакет Nix неизменяем и отстаёт от npm
  # (2.1.300 против 2.1.306), тогда как установка npm в доступный на запись
  # префикс обновляется одной командой (`make agents-update`; автообновление
  # выключено 2026-11-13 -- DISABLE_AUTOUPDATER в modules/nixos/packages/
  # claude-code.nix). Обёртка `claude` предпочитает ~/.npm-global/bin/claude
  # и откатывается к пакету Nix, поэтому сбой здесь лишь оставляет более
  # старую версию. Node берётся из mise (bootstrap выше), npm -- через
  # `mise exec`. Идемпотентно: пропускается, когда уже установлено --
  # обновления дальше -- только руками (make agents-update). Никогда не валит switch
  # (нет сети, mise недоступен).
  home.activation.claudeCodeNpm = lib.hm.dag.entryAfter [ "miseGlobalTools" ] ''
    if [ ! -x "$HOME/.npm-global/bin/claude" ]; then
      run ${pkgs.mise}/bin/mise exec node@lts -- \
        npm install -g --prefix "$HOME/.npm-global" @anthropic-ai/claude-code \
        || echo "claudeCodeNpm: npm install failed, the Nix claude-code stays in use" >&2
    fi
  '';

  # opencode -- так же из npm, а не из nixpkgs (2026-11-13, просьба: «как
  # claude, не из никса», версия 2). v2 -- это пакет @opencode/cli (бинари
  # `opencode` и `opencode2`), v1 -- opencode-ai; kandev знает оба
  # (managedruntime, OpenCodeV1Package/V2Package). Обновляется сам (как
  # Claude), здесь только первая установка. Проверено: 2.3.0 читает наш
  # ~/.config/opencode/opencode.json (провайдер litellm), glm-5.2 отвечает.
  # Запуск -- через обёртку `opencode` в desktop-apps.nix: ~/.npm-global/bin
  # нарочно не в PATH (там и голый claude мимо своей обёртки).
  home.activation.opencodeNpm = lib.hm.dag.entryAfter [ "claudeCodeNpm" ] ''
    if [ ! -x "$HOME/.npm-global/lib/node_modules/@opencode/cli/bin/opencode.exe" ]; then
      run ${pkgs.mise}/bin/mise exec node@lts -- \
        npm install -g --prefix "$HOME/.npm-global" @opencode/cli \
        || echo "opencodeNpm: npm install failed (opencode не будет запускаться)" >&2
    fi
    # Плагин opencode-plugin-litellm (модели шлюза) -- тоже заранее из npm, а
    # не "пакет@latest" в opencode.json (2026-11-13). Иначе opencode v2 ставит
    # его сам при первом запуске: ~485 МБ зависимостей (@opencode/plugin тянет
    # почти весь opencode), 20-40 с, а пока ставится, любой запрос получает
    # "Location plugins did not finish activating". Короткие запуски
    # (`opencode models`, проба kandev) обрываются раньше, и установка
    # начинается заново -- в agent-vm она так ни разу и не завершилась
    # ("failed to refresh opencode model" в kandev). opencode.json ссылается на
    # каталог пакета через file://<домашний каталог>/... (`~` там не раскрывается).
    # Версия закреплена (opencode.litellmPluginVersion, modules/nixos/opencode.nix):
    # ставится заново, когда установленная отличается от неё.
    plugin_want=${lib.escapeShellArg osConfig.opencode.litellmPluginVersion}
    plugin_have=$(${pkgs.jq}/bin/jq -r .version "$HOME/.npm-global/lib/node_modules/opencode-plugin-litellm/package.json" 2>/dev/null || true)
    if [ "$plugin_have" != "$plugin_want" ]; then
      run ${pkgs.mise}/bin/mise exec node@lts -- \
        npm install -g --prefix "$HOME/.npm-global" "opencode-plugin-litellm@$plugin_want" \
        || echo "opencodeNpm: plugin install failed (opencode не увидит модели шлюза)" >&2
    fi
  '';

  # Добавление библиотек выше в home.packages лишь делает симлинки на их
  # заголовки/.so/.pc в каталоге профиля пользователя -- это НЕ заставляет
  # gcc/pkg-config искать там. Путь поиска обёртки gcc из nixpkgs жёстко
  # задаётся при оборачивании по её собственным объявленным входам (glibc и
  # её собственные заголовки), а не по тому, что случайно перечислено в
  # home.packages; исправление (подтверждено рабочим в entrypoint бывшей
  # agent-sandbox, то же обоснование годится для обычного интерактивного
  # шелла) -- указать gcc/pkg-config на них явно через эти стандартные
  # переменные окружения, которые оба инструмента ищут *в дополнение* к
  # своим жёстко заданным умолчаниям. Больше ничто в этом репозитории их не
  # задаёт (проверено), так что обычное присваивание подходит -- нет
  # существующего значения, которое нужно сохранить.
  home.sessionVariables = {
    # Хостовый двойник ~/.npm-global в VM (agent-vm.nix): каждый
    # `npm install -g` -- включая самообновление самого Claude Code, который
    # запускает npm в *текущем* префиксе -- попадает в ~/.npm-global, где
    # ищет обёртка `claude`. Без этого апдейтер ставил claude в каталог node
    # у mise (2026-10-22), который первый в PATH, перекрывал обёртку и
    # отправлял claude в ~/.claude до введения аккаунтов (логин «пропадал»).
    # Для вступления в силу нужен повторный вход в сессию.
    NPM_CONFIG_PREFIX = "$HOME/.npm-global";
    CPATH = lib.concatMapStringsSep ":" (p: "${p.dev}/include") rubyBuildLibs;
    LIBRARY_PATH = lib.concatMapStringsSep ":" (p: "${lib.getLib p}/lib") rubyBuildLibs;
    PKG_CONFIG_PATH = lib.concatMapStringsSep ":" (p: "${p.dev}/lib/pkgconfig") rubyBuildLibs;
    MISE_ALL_COMPILE = "false";
    # Ruby: предкомпилированный (2026-11-09; до этого с 2026-11-06 был
    # MISE_RUBY_COMPILE=true -- локальная компиляция). Причина смены:
    # локально собранный nix-gcc Ruby использует glibc из store, поэтому
    # nix-ld и NIX_LD_LIBRARY_PATH он игнорирует, и гемы, грузящие библиотеки
    # через FFI/dlopen по имени (ruby-vips -> libvips.so.42), падали при
    # запуске; чинить это пришлось бы глобальным LD_LIBRARY_PATH (не
    # рекомендуется upstream nix-ld) либо окружением на каждый проект.
    # Предкомпилированный Ruby идёт через nix-ld, и общесистемный
    # programs.nix-ld.libraries (modules/nixos/nix-ld.nix) закрывает такие
    # библиотеки одной строкой. Цена: RbConfig такого Ruby прошивает
    # /bin/mkdir и /usr/bin/install, которых на NixOS нет, -- их даёт
    # systemd.tmpfiles в modules/nixos/nix-ld.nix. Без этих симлинков
    # нативные гемы собираются и падают на `make install` (Error 127).
    # Проверено 2026-11-09 на ruby 3.4.5 (stackprof, pg, ruby-vips); старые
    # версии (2.5.1, 3.3.x) на предкомпилированный путь НЕ проверялись -- если
    # для версии нет бинаря, mise может не собрать её сам: тогда на время
    # поставить MISE_RUBY_COMPILE=true в окружении для этой установки.
    # Уже установленные Ruby, собранные локально, нужно переустановить:
    #   mise uninstall ruby@X && mise install ruby@X
    MISE_RUBY_COMPILE = "false";
  };
}
