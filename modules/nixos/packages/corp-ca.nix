# Корпоративные CA из бандла, который организация выкладывает сама
# (2026-11-12; параметризовано 2026-11-13 -- адрес бандла, организация и список
# имён приходят из локальных настроек через modules/nixos/corp-ca.nix, в git
# их нет).
#
# Почему fetchurl с хешем, а не скачивание при загрузке/по таймеру: это якоря
# доверия всей системы. Без хеша любая подмена файла на сайте молча меняла бы,
# каким серверам верит машина. С хешем результат воспроизводим, а обновление --
# одна команда:
#   make certs-update   (пересчитывает corpCa.hash в локальных настройках)
# После неё -- обычный `make switch`; старые сертификаты заменяются целиком, не
# копятся (в store новая производная, старая уйдёт при сборке мусора).
#
# Из бандла берутся только сертификаты с O=<organization>. Посторонние корни,
# которые организация может положить туда же (например Russian Trusted Root
# CA), отбрасываются: доверять им -- отдельное решение.
#
# Зачем корень, а не только промежуточный CA (найдено 2026-11-12): внутренний
# сервис может отдавать только лист без цепочки. curl/OpenSSL и NSS (Firefox,
# Chrome) принимают промежуточный CA как якорь (PARTIAL_CHAIN), а Ruby
# OpenSSL::X509::Store по умолчанию -- нет, ему нужна цепочка до
# самоподписанного корня ("unable to get issuer certificate").
#
# Сборка падает, если в бандле нет самоподписанного корня `root`, если какой-то
# промежуточный им не подписан, или если набор сертификатов разошёлся со
# списком `names` (его использует политика Firefox, которой нужны пути к файлам
# заранее, при eval) -- тогда поправить список.
#
# Имя файла сертификата: его CN без префикса `cnPrefix`, в нижнем регистре,
# пробелы -> дефисы ("ACME WWW CA" -> www-ca.crt).
{ lib, fetchurl, runCommand, openssl, url, hash, organization, cnPrefix, root, names }:
let
  bundle = fetchurl { inherit url hash; };
in
runCommand "corp-ca"
  {
    nativeBuildInputs = [ openssl ];
    passthru = { inherit names bundle; };
  }
  ''
    mkdir -p $out split
    # Бандл -> по файлу на сертификат (политика Firefox и certutil берут
    # один сертификат из файла).
    awk '/BEGIN CERT/{n++} n{print > ("split/" n ".pem")}' ${bundle}

    for f in split/*.pem; do
      org=$(openssl x509 -in "$f" -noout -subject -nameopt multiline \
        | sed -n 's/^ *organizationName *= //p')
      [ "$org" = ${lib.escapeShellArg organization} ] || continue
      cn=$(openssl x509 -in "$f" -noout -subject -nameopt multiline \
        | sed -n 's/^ *commonName *= //p')
      # "ACME Staff HP CA" -> staff-hp-ca
      name=$(echo "''${cn#${lib.escapeShellArg cnPrefix}}" | tr 'A-Z ' 'a-z-')
      openssl x509 -in "$f" -out "$out/$name.crt"
    done

    root=$out/${root}.crt
    [ -f "$root" ] || { echo "в бандле нет корня ${root} (O=${organization})" >&2; exit 1; }
    [ "$(openssl x509 -in $root -noout -subject)" = \
      "$(openssl x509 -in $root -noout -issuer | sed 's/^issuer/subject/')" ] \
      || { echo "${root} не самоподписанный" >&2; exit 1; }
    for c in $out/*.crt; do
      openssl verify -no-CApath -CAfile $root "$c" >/dev/null \
        || { echo "$c не подписан корнем ${root}" >&2; exit 1; }
    done

    expected="${builtins.concatStringsSep " " names}"
    got=$(cd $out && ls *.crt | sed 's/\.crt$//' | sort | tr '\n' ' ')
    want=$(printf '%s\n' $expected | sort | tr '\n' ' ')
    [ "$got" = "$want" ] || {
      echo "набор CA в бандле изменился: есть [$got], ожидается [$want]" >&2
      echo "поправить corpCa.names в локальных настройках" >&2
      exit 1
    }

    # Все сразу одним файлом -- для security.pki.certificateFiles.
    cat $out/*.crt > $out/bundle.crt
  ''
