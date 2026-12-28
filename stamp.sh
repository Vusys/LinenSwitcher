#!/bin/sh
# Prints the build number, and writes it and the version from `control` into the settings pane's Info.plist.
# `stamp.sh next` moves on to the next build number first.
cd "$(dirname "$0")" || exit 1

build=$(cat build-number)
if [ "$1" = next ]; then
    build=$((build + 1))
    echo "$build" > build-number
fi

version=$(sed -n 's/^Version: //p' control)
sed -e "s/@VERSION@/$version/" -e "s/@BUILD@/$build/" prefs/Info.plist.in > prefs/Resources/Info.plist
echo "$build"
