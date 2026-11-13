# Корпоративные CA RNDSOFT, скачанные по ссылке компании (2026-11-12).
#
# Источник: https://rnds.pro/certs/bundle_ca.crt -- бандл, который компания
# выкладывает сама. https://rnds.pro/certs/rndswww.crt отдельно не берём: тот
# же RNDSOFT WWW CA уже лежит в бандле (отпечаток совпадает), была бы копия.
#
# Почему fetchurl с хешем, а не скачивание при загрузке/по таймеру: это якоря
# доверия всей системы. Без хеша любая подмена файла на сайте молча меняла бы,
# каким серверам верит машина. С хешем результат воспроизводим, а обновление --
# одна команда:
#   make certs-update   (пересчитывает hash ниже по текущему файлу на сайте)
# После неё -- обычный `make switch`; старые сертификаты заменяются целиком, не
# копятся (в store новая производная, старая уйдёт при сборке мусора).
#
# Из бандла берутся только сертификаты с O=RNDSOFT LLC. Russian Trusted Root CA
# (Минцифры), который там тоже есть, отбрасывается: к внутренним сервисам
# отношения не имеет, доверять ему -- отдельное решение.
#
# Зачем корень, а не только WWW CA (найдено 2026-11-12): signer.sentinel.rnds.local
# отдаёт только лист без цепочки. curl/OpenSSL и NSS (Firefox, Chrome)
# принимают промежуточный CA как якорь (PARTIAL_CHAIN), а Ruby
# OpenSSL::X509::Store по умолчанию -- нет, ему нужна цепочка до
# самоподписанного корня ("unable to get issuer certificate"). Промежуточные
# нужны потому, что сервисы, как signer, могут не присылать их сами.
#
# Сборка падает, если в бандле нет самоподписанного RNDSOFT Infrastructure CA,
# если какой-то промежуточный им не подписан, или если набор сертификатов
# разошёлся со списком `names` (его использует политика Firefox, которой нужны
# пути к файлам заранее, при eval) -- тогда поправить список.
{ fetchurl, runCommand, openssl }:
let
  names = [
    "infrastructure-ca" # корень, самоподписанный, до 2101
    "www-ca" # им подписан *.sentinel.rnds.local
    "services-ca"
    "staff-ca"
    "staff-hp-ca"
    "customers-ca"
  ];

  bundle = fetchurl {
    url = "https://rnds.pro/certs/bundle_ca.crt";
    hash = "sha256-74pww+pTAoR6a70xoD16h6WrQ0Jk4nd3lT3hVW1g+2E=";
  };
in
runCommand "rndsoft-ca"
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
      [ "$org" = "RNDSOFT LLC" ] || continue
      cn=$(openssl x509 -in "$f" -noout -subject -nameopt multiline \
        | sed -n 's/^ *commonName *= //p')
      # "RNDSOFT Staff HP CA" -> staff-hp-ca
      name=$(echo "$cn" | sed 's/^RNDSOFT //' | tr 'A-Z ' 'a-z-')
      openssl x509 -in "$f" -out "$out/$name.crt"
    done

    root=$out/infrastructure-ca.crt
    [ -f "$root" ] || { echo "в бандле нет RNDSOFT Infrastructure CA" >&2; exit 1; }
    [ "$(openssl x509 -in $root -noout -subject)" = \
      "$(openssl x509 -in $root -noout -issuer | sed 's/^issuer/subject/')" ] \
      || { echo "infrastructure-ca не самоподписанный" >&2; exit 1; }
    for c in $out/*.crt; do
      openssl verify -no-CApath -CAfile $root "$c" >/dev/null \
        || { echo "$c не подписан корнем RNDSOFT" >&2; exit 1; }
    done

    expected="${builtins.concatStringsSep " " names}"
    got=$(cd $out && ls *.crt | sed 's/\.crt$//' | sort | tr '\n' ' ')
    want=$(printf '%s\n' $expected | sort | tr '\n' ' ')
    [ "$got" = "$want" ] || {
      echo "набор CA в бандле изменился: есть [$got], ожидается [$want]" >&2
      echo "поправить names в modules/nixos/packages/rndsoft-ca.nix" >&2
      exit 1
    }

    # Все сразу одним файлом -- для security.pki.certificateFiles.
    cat $out/*.crt > $out/bundle.crt
  ''
