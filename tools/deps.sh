#!/bin/bash
set -euo pipefail
mkdir -p .baseline/deps
cd .baseline/deps
apt-get --print-uris download libswitch-perl libconfig-inifiles-perl libdate-calc-perl libcarp-clan-perl libbit-vector-perl libdevice-serialport-perl libdigest-crc-perl libterm-readkey-perl libio-socket-multicast-perl libio-interface-perl > packages
while read -r url file size hash; do
  url=${url//\'/}
  curl -fsSL "https://archive.ubuntu.com/ubuntu/${url#*/ubuntu/}" -o "$file"
  echo "${hash#SHA512:}  $file" | sha512sum -c -
  dpkg-deb -x "$file" .
done < packages
curl -fsSLO https://cpan.metacpan.org/authors/id/H/HE/HESSU/Ham-APRS-FAP-1.21.tar.gz
echo 'e01b455d46f44710dbcf21b6fa843f09358ce60eee1c4141bc74e0a204d3a020  Ham-APRS-FAP-1.21.tar.gz' | sha256sum -c -
mkdir -p lib/Ham/APRS
tar -xOf Ham-APRS-FAP-1.21.tar.gz Ham-APRS-FAP-1.21/IS.pm > lib/Ham/APRS/IS.pm
