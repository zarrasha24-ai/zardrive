#!/bin/bash
# Native food screens (owner, 6 Dec 2026): the Rubik font files the customer app needs (zarrasha.store font, SIL Open Font License),
# made from the Google Fonts variable file as fixed weights 400–900 so Android shows the same weights as the website.
set -e
D=apps/passenger/assets/fonts; mkdir -p $D
[ -f $D/Rubik-Black.ttf ] && exit 0
python3 -m pip install -q fonttools >/dev/null
curl -sfL -o /tmp/Rubik-var.ttf "https://raw.githubusercontent.com/google/fonts/main/ofl/rubik/Rubik%5Bwght%5D.ttf"
curl -sfL -o $D/OFL.txt "https://raw.githubusercontent.com/google/fonts/main/ofl/rubik/OFL.txt" || true
for p in "400 Regular" "500 Medium" "600 SemiBold" "700 Bold" "800 ExtraBold" "900 Black"; do set -- $p
  python3 -m fontTools.varLib.instancer -q -o $D/Rubik-$2.ttf /tmp/Rubik-var.ttf wght=$1
done
ls -la $D
