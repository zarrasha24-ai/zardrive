#!/bin/bash
# update 836g (owner, 13 Dec 2026: "only single app for all one app"): ZarRide Driver App has two Shorebird releases on the live
# app id — the APK riders install from our link and the same app from Google Play. Prints both release versions (one per line)
# so a live [patch] reaches both. Needs GH_TOKEN. Prints nothing if it cannot tell (the caller then patches "latest").
set -u
R=zarrasha24-ai/zardrive; T=$(mktemp -d)
gh release download rider-live -R $R -p 'Zarrasha-Rider-Flutter.apk' -D "$T" >/dev/null 2>&1 || true
AAPT=$(ls -d ${ANDROID_HOME:-/usr/local/lib/android/sdk}/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
if [ -s "$T/Zarrasha-Rider-Flutter.apk" ] && [ -n "$AAPT" ]; then
  B=$("$AAPT" dump badging "$T/Zarrasha-Rider-Flutter.apk" 2>/dev/null | head -1)
  VC=$(printf '%s' "$B" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p"); VN=$(printf '%s' "$B" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
  [ -n "$VC" ] && [ -n "$VN" ] && echo "$VN+$VC"
fi
# Play bundles made as Shorebird releases are named ZarRide-Driver-App-Play-<name>-<code>.aab
P=$(gh api repos/$R/releases/tags/rider-play -q '.assets[].name' 2>/dev/null | sed -n 's/^ZarRide-Driver-App-Play-\(.*\)-\([0-9]*\)\.aab$/\1+\2/p' | sort -t+ -k2 -n | tail -1)
# update ntm1: the 31 Dec bundle's file says 2.2.0-5068 but the app in it is 2.2.2
[ "$P" = "2.2.0+5068" ] && P="2.2.2+5068"
[ -n "$P" ] && echo "$P"
# update 836o (owner, 14 Dec 2026: "higher version"): riders still on the 13 Dec app (2.1.0, build 149) keep getting silent updates
# until they install 2.2.0
echo "2.1.0+149"
rm -rf "$T"; true
