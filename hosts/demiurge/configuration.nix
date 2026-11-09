# Машина "demiurge". Всё общее лежит в ../common.nix; этот файл только даёт
# имя машине. Её отчёт о железе, ./facter.json, пишет bin/install-host на самой
# машине, и он коммитится.
{
  imports = [ ../common.nix ];
  networking.hostName = "demiurge";

  # Throne (прокси) на этом конкретном хосте уже настроен и работает -- см.
  # собственный комментарий в hosts/common.nix о том, почему это не может быть
  # общим значением по умолчанию (ломает первую сборку свежей установки на
  # любом ДРУГОМ хосте, до того как там появится ЕГО Throne).
  desktopApps.rubymine.enable = true;

  # VM агентов (modules/nixos/agent-vm.nix) видит ровно эти папки хоста, по
  # тем же путям (это были папки групп my/work-rnds старой agent-sandbox).
  # Монтирование на запись -- это канал обратно на хост (подложенные
  # .git/hooks, .envrc...): см. текст опции.
  agentVm = {
    mounts = [
      { path = "/home/max/code/my"; }
      { path = "/home/max/code/learn"; }
      { path = "/home/max/code/sfedu"; }
      { path = "/home/max/code/work/rnds"; }
    ];
    claudeAccounts = [ "personal" "work" ];
    # kandev кладёт сюда worktree'ы своих задач, чтобы они были видны на хосте
    # (внутри монтирования на запись ~/code/work/rnds; сама по себе не
    # репозиторий git).
    kandevTasksDir = "/home/max/code/work/rnds/.worktrees";
  };
}
