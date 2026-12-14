#!/usr/bin/env bash
# Print the publish metadata for one image family as key=value lines (GITHUB_OUTPUT format).
#
#   scripts/image-meta.sh <family>        e.g. java -> java-builder + java-runtime
#
# Everything derives from the checked-out commit, never from wall-clock time, so a re-run on
# the same commit (the weekly schedule) yields the same labels, tags and image digests.
set -euo pipefail

family="${1:?usage: image-meta.sh <family>}"
builder="images/${family}-builder/Dockerfile"
runtime="images/${family}-runtime/Dockerfile"

# Toolchain version from the io.github.patricks-org.<toolchain>.version label (ADR 0008).
toolchain_version() {
  sed -n 's/.*io\.github\.patricks-org\.[a-z0-9-]*\.version="\([^"]*\)".*/\1/p' "$1" | head -1
}
vb="$(toolchain_version "$builder")"
vr="$(toolchain_version "$runtime")"
if [[ -z "$vb" || "$vb" != "$vr" ]]; then
  echo "::error file=$builder::Toolchain version labels disagree: builder '$vb', runtime '$vr'. Both images must ship the same toolchain build; bump them together." >&2
  exit 1
fi

epoch="$(git log -1 --format=%ct)"
sha="$(git rev-parse HEAD)"
utc() { date -u -d "@$epoch" "$1" 2>/dev/null || date -u -r "$epoch" "$1"; } # GNU, then BSD

full="${vb%%+*}"   # 21.0.13.1+2 -> 21.0.13.1
major="${full%%.*}" # -> 21

echo "toolchain-version=$vb"
echo "epoch=$epoch"
echo "created=$(utc +%Y-%m-%dT%H:%M:%SZ)"
echo "revision=$sha"
echo "tag-major=$major"
echo "tag-full=$full"
echo "tag-immutable=$full-$(utc +%Y%m%d)-${sha:0:7}"
