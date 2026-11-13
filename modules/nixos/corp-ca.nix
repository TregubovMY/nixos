# Доверие к корпоративным CA RNDSOFT (2026-11-11/12): ими подписаны внутренние
# сервисы `*.rnds.local` (например, signer.sentinel.rnds.local); в публичных
# хранилищах их нет, поэтому curl/Ruby/браузеры давали "unable to get (local)
# issuer certificate". Откуда сертификаты, почему нужен корень и как обновлять
# -- modules/nixos/packages/rndsoft-ca.nix.
#
# Покрывает систему (/etc/ssl/certs: curl, Ruby из mise -- его cert.pem
# симлинк на системный бандл, git и пр.) и Firefox. Chrome --
# modules/home/corp-ca-chrome.nix. Контейнеры podman и agent-VM системное
# хранилище хоста не наследуют.
{ pkgs, ... }:
let
  rndsoftCa = pkgs.callPackage ./packages/rndsoft-ca.nix { };
in
{
  security.pki.certificateFiles = [ "${rndsoftCa}/bundle.crt" ];

  programs.firefox.policies.Certificates.Install =
    map (n: "${rndsoftCa}/${n}.crt") rndsoftCa.names;
}
