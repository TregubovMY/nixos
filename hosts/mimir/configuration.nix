# Машина "mimir" (ноутбук). Всё общее лежит в ../common.nix;
# этот файл только даёт имя машине. Её отчёт о железе, ./facter.json, пишет
# bin/install-host на самой машине, и он коммитится.
{
  imports = [ ../common.nix ];
  networking.hostName = "mimir";
}
