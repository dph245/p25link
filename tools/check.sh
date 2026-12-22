#!/bin/bash
set -eu
python3 -B -m unittest discover -s t -p "test_*.py"
d="$PWD/.baseline/deps"
libs="$d/usr/share/perl5:$d/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)/perl5/5.38:$d/lib"
deb=installer/p25link_2.40-8.deb
echo "4ee47e4ee695e4e76a019f7b8381c04cb4c09daef4465910449f274286940ca4  $deb" | sha256sum -c -
dpkg-deb -x "$deb" .baseline
for src in "$PWD" "$PWD/.baseline/opt/p25link"; do
  echo "Testing $src"
  export PERL5LIB="$src:$libs"
  perl -c "$src/p25link.pl"
  if [[ "$src" == "$PWD" ]]; then
    prove -v $(find t -name "*.t" ! -name baseline.t | sort)
  else
    prove -v t/baseline.t
  fi
done
