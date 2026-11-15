# Доверие к корпоративным CA (2026-11-11/12): ими подписаны внутренние сервисы
# работодателя; в публичных хранилищах их нет, поэтому curl/Ruby/браузеры
# давали "unable to get (local) issuer certificate". Откуда сертификаты, почему
# нужен корень и как обновлять -- modules/nixos/packages/corp-ca.nix.
#
# Сами значения (адрес бандла, хеш, организация, имена) -- в локальных
# настройках (local.example/default.nix): в git их нет, без них модуль
# выключен.
#
# Покрывает систему (/etc/ssl/certs: curl, Ruby из mise -- его cert.pem
# симлинк на системный бандл, git и пр.) и Firefox. Chrome --
# modules/home/corp-ca-chrome.nix. Контейнеры podman и agent-VM системное
# хранилище хоста не наследуют.
{ config, lib, pkgs, ... }:
let
  cfg = config.corpCa;
  str = lib.mkOption { type = lib.types.str; };
in
{
  options.corpCa = {
    enable = lib.mkEnableOption "trust in the organization's own CA bundle (system, Firefox, Chrome)";
    url = str // { description = "Where the organization publishes its CA bundle (PEM)."; };
    hash = str // { description = "SRI hash of that bundle; `make certs-update` refreshes it."; };
    organization = str // { description = "Only certificates with this O= are taken from the bundle."; };
    cnPrefix = lib.mkOption { type = lib.types.str; default = ""; description = "Prefix cut from each CN when naming the files."; };
    root = str // { description = "File name (without .crt) of the self-signed root."; };
    names = lib.mkOption { type = lib.types.listOf lib.types.str; description = "Expected certificate file names; the build fails when the bundle differs."; };
    nickPrefix = lib.mkOption { type = lib.types.str; default = "corp"; description = "Nickname prefix in Chrome's NSS database (<prefix>-<name>)."; };
    package = lib.mkOption { type = lib.types.package; readOnly = true; internal = true; };
  };

  config = lib.mkIf cfg.enable {
    corpCa.package = pkgs.callPackage ./packages/corp-ca.nix {
      inherit (cfg) url hash organization cnPrefix root names;
    };
    security.pki.certificateFiles = [ "${cfg.package}/bundle.crt" ];
    programs.firefox.policies.Certificates.Install =
      map (n: "${cfg.package}/${n}.crt") cfg.names;
  };
}
