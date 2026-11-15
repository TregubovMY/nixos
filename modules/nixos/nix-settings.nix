# Включает nix-command + flakes на уровне всей системы -- пробел, найденный
# вживую: каждому вызову nixos-install/nixos-rebuild требовался ручной обход
# через NIX_CONFIG (nixos-install/nixos-rebuild -- это собственные
# скрипты-обёртки, а не сам `nix`, поэтому они не принимают
# --extra-experimental-features). После развёртывания этого у собственного
# /etc/nix/nix.conf установленной системы включены обе возможности, так что
# для любого будущего вызова `nix`/`nixos-rebuild` на этом хосте обходы по
# одной команде больше не нужны.
{
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Автоочистка стора — запрошено live 2026-08-13, на фоне явного
  # дискового бюджета из CLAUDE.md (машина разработки без запасного
  # диска, ENOSPC у случайного процесса — угроза самой системе, не
  # просто неудобство).
  #
  # --delete-older-than, а НЕ `nix-collect-garbage -d`: последнее рушит
  # все прошлые generations сразу же, без окна на откат. С
  # --delete-older-than старые generations (и их непереживающие GC
  # store-пути) чистятся только по возрасту, оставляя реальную
  # возможность отката на недавние поколения.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # Дедупликация одинаковых файлов в сторе через хардлинки — чистый
  # выигрыш по месту почти без цены (небольшой CPU-оверхед на build).
  nix.settings.auto-optimise-store = true;

  # Подстраховка на лету: если во время сборки свободное место падает
  # ниже min-free, nix-daemon сам чистит старое (после nix.gc'а есть что
  # чистить -- --delete-older-than освобождает generations под GC) до
  # max-free, не дожидаясь следующего еженедельного прогона gc. Прямое
  # смягчение ENOSPC-риска, описанного в CLAUDE.md.
  nix.settings.min-free = 2 * 1024 * 1024 * 1024; # 2GiB
  nix.settings.max-free = 10 * 1024 * 1024 * 1024; # 10GiB

  # Записи trusted-users здесь намеренно нет -- `root` уже входит в них по
  # умолчанию самого Nix (man nix.conf), а каждый `nixos-rebuild
  # switch`/`build-vm` в этом репозитории и так запускается через `sudo`, то
  # есть уже общается с nix-daemon как доверенный пользователь. Именно
  # поэтому рецепт с прокси через `impure-env` из docs/NIX-HOWTO.md («Собрать
  # пакет, который блокируют без прокси») работает вообще без постоянных
  # изменений nix.conf -- найдено вживую 2026-10-19 при разборе fetchurl
  # RubyMine (download.jetbrains.com отвечает HTTP 451 для IP из РФ, см.
  # комментарий к desktopApps.rubymine.enable в hosts/common.nix). Явное
  # добавление `max`/`@wheel` сюда ничего не дало бы сверх уже
  # покрытого, зато распространило бы предупреждение самого man nix.conf
  # («equivalent to giving that user root access») на более широкий набор
  # команд, чем просто `sudo nixos-rebuild`.

  # fsync для путей хранилища ДО их регистрации в базе Nix. 2026-11-15: свет
  # пропал во время вычисления -- 40 файлов .drv остались нулевой длины, но в
  # базе числились годными, Nix их не перезаписывал, и каждая сборка падала с
  # "error parsing derivation ...: file is empty (possible filesystem
  # corruption)" (лечение -- docs/NIX-HOWTO.md, «После аварийного выключения»).
  # По умолчанию Nix синхронизирует только свою базу (fsync-metadata), но не
  # содержимое путей. Цена: запись в хранилище заметно медленнее на сборках с
  # тысячами мелких файлов; для настольной машины без ИБП -- оправдано.
  nix.settings.fsync-store-paths = true;
}
