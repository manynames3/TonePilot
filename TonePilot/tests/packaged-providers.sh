#!/bin/zsh
# Exercise the shipped modules with the bundled Node, outside the source tree.
set -euo pipefail
root="${0:A:h:h}"
app="${1:?Supply TonePilot.app}"
contents="${app:A}/Contents"
engine="$contents/Resources/TonePilotEngine"
[[ ! -e "$engine/node_modules" ]] || { echo "Unbundled SDK tree in app" >&2; exit 1; }
[[ -s "$engine/Third-Party Notices.txt" ]] || { echo "Missing SDK notices" >&2; exit 1; }
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Cloud"
cp -R "$engine" "$stage/Engine"
cp -R "$root/tests" "$root/Benchmarks" "$stage/"
cp "$root/Cloud/"{handler,license}.mjs "$stage/Cloud/"
cd "$stage"
"$contents/Helpers/node" --test tests/providers.test.mjs
