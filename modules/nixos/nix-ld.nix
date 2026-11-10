# nix-ld: позволяет обычным предкомпилированным динамически слинкованным
# бинарникам Linux запускаться на NixOS, несмотря на отсутствие настоящей
# раскладки FHS (по умолчанию нет /lib64/ld-linux-x86-64.so.2 -- вместо него
# NixOS кладёт туда намеренную заглушку-загрузчик, nixos/modules/config/stub-ld.nix,
# которая громко падает именно в этом случае). Конкретно чинит
# modules/home/mise.nix: бэкенды node/python/go/ruby у mise по умолчанию
# скачивают предкомпилированные бинарники апстрима, которые иначе падают с
# "cannot execute: required file not found" (отсутствует интерпретатор ELF) --
# подтверждено вживую в бывшем контейнере agent-sandbox (теперь в ветке
# `agent-sandbox`), у которого не было модульной системы NixOS и то же
# исправление приходилось делать руками. Это поддерживаемый апстримом модуль
# (nixos/modules/programs/nix-ld.nix), а не самодельный обходной путь --
# один флаг, набор библиотек по умолчанию уже покрывает типичные случаи
# (openssl/zlib/curl/собственная среда выполнения C++ у glibc/...).
{ pkgs, ... }:
{
  programs.nix-ld.enable = true;

  # Библиотеки, которые гемы грузят уже при ЗАПУСКЕ через FFI/dlopen по
  # имени (их нет ни в каком RUNPATH): сюда -- общесистемно, без LD_LIBRARY_PATH.
  # Работает ТОЛЬКО для предкомпилированного Ruby из mise (его ELF-интерпретатор
  # -- /lib64/ld-linux..., то есть nix-ld); у Ruby, собранного локально
  # nix-gcc, интерпретатор из store и NIX_LD_LIBRARY_PATH он игнорирует
  # (см. modules/home/mise.nix, MISE_RUBY_COMPILE).
  # Воспроизведено и проверено 2026-11-09 на предсобранном ruby 3.4.5:
  # `require "vips"` падал с "Could not open library 'vips.so.42'", с vips в
  # NIX_LD_LIBRARY_PATH -- `Vips.version_string` => 8.18.7.
  # Списки МЕРЖАТСЯ с умолчаниями модуля (там обычное присваивание, не
  # mkDefault) -- zlib/openssl/curl и прочие остаются.
  # Новая dlopen-библиотека гема -- одна строка здесь (гемам, которые линкуют
  # libpq/libyaml и т.п. при сборке, это НЕ нужно: gcc записывает их в RUNPATH).
  programs.nix-ld.libraries = with pkgs; [ vips ];

  # Предкомпилированный Ruby прошивает в RbConfig пути сборочной машины:
  # MKDIR_P=/bin/mkdir и INSTALL=/usr/bin/install. На NixOS их нет, и каждый
  # `gem install` гема с нативным расширением компилируется, а затем падает на
  # `make install` (Error 127; воспроизведено 2026-11-09 -- нужны ОБА пути:
  # только с /bin/mkdir падает уже на /usr/bin/install). Два точечных симлинка
  # вместо services.envfs (тот подменяет весь /bin и /usr/bin через FUSE --
  # тяжелее, и отвергнут ранее). Проверено в user namespace с этими двумя
  # путями: stackprof, pg собираются и ставятся.
  systemd.tmpfiles.rules = [
    "L+ /bin/mkdir - - - - ${pkgs.coreutils}/bin/mkdir"
    "L+ /usr/bin/install - - - - ${pkgs.coreutils}/bin/install"
  ];
}
