#!/usr/bin/env bash
# Builds addons/manalens/android/manalens-install-referrer.aar, the Android
# plugin of the Manalens Godot SDK (P-3032), from the files in this folder.
#
#   android/build-aar.sh
#
# Needs a JDK 17 or later (javac and jar) and curl. No Android SDK and no
# Gradle: javac compiles against the Godot library (Maven Central), the Play
# Install Referrer library (Google Maven) and the Android API stubs (Maven
# Central), and jar packs the AAR. The game's Gradle build dexes it. The
# downloads are checked against the SHA-256 sums below. The output has fixed
# timestamps, so the same sources give the same file.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
out="$here/../addons/manalens/android/manalens-install-referrer.aar"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fetch() { # url sha256 file
  curl --fail --silent --show-error --location --retry 3 -o "$work/$3" "$1"
  echo "$2  $work/$3" | sha256sum --check --strict --quiet
}

# The oldest Godot with v2 plugins (4.2): the API the plugin uses is the same in later versions.
fetch https://repo1.maven.org/maven2/org/godotengine/godot/4.2.0.stable/godot-4.2.0.stable.aar \
  a96ab588e0b35c7eed7b556cea91aa8336a7dc0801284bd4224fff195e58b173 godot.aar
fetch https://dl.google.com/dl/android/maven2/com/android/installreferrer/installreferrer/2.2/installreferrer-2.2.aar \
  7112e592c429949787c168c5ac62721144a73b649050684557fdbdba5dd3b66a installreferrer.aar
fetch https://repo1.maven.org/maven2/com/google/android/android/4.1.1.4/android-4.1.1.4.jar \
  84072541cbb711eff89f7277100ff854929a446dba7ceb1b195c340e0b4fd3cb android.jar

mkdir -p "$work/godot" "$work/installreferrer" "$work/classes" "$work/aar"
(cd "$work/godot" && jar xf ../godot.aar classes.jar)
(cd "$work/installreferrer" && jar xf ../installreferrer.aar classes.jar)

javac --release 8 -Xlint:-options -Werror -nowarn \
  -cp "$work/android.jar:$work/godot/classes.jar:$work/installreferrer/classes.jar" \
  -d "$work/classes" "$here/ManalensInstallReferrer.java"

date=2026-01-01T00:00:00Z
jar --create --no-manifest --date="$date" --file "$work/aar/classes.jar" -C "$work/classes" .
cp "$here/AndroidManifest.xml" "$here/proguard.txt" "$work/aar/"
: > "$work/aar/R.txt"
mkdir -p "$(dirname "$out")"
rm -f "$out"
(cd "$work/aar" && jar --create --no-manifest --date="$date" --file "$out" AndroidManifest.xml R.txt classes.jar proguard.txt)
echo "wrote $out"
unzip -l "$out"
