#!/usr/bin/env bash
# Freshness check: is every upstream image we pin by digest still what its tag points at?
#
#   scripts/check-upstream.sh [Dockerfile...]     default: images/*/Dockerfile
#
# Covers FROM lines and the `# syntax=` frontend. A moved tag means upstream shipped a new
# build (usually OS/CVE fixes): the fix is a reviewed PR that bumps the pinned digest, which
# then publishes new platform images that apps pick up by digest. Rebuilding on a schedule
# can't do this by itself, because every input is pinned (ADR 0008).
set -euo pipefail

if (($# == 0)); then set -- images/*/Dockerfile; fi
stale=0

check() { # check <file> <name:tag@sha256:...>
  local file="$1" ref="$2" pinned current
  pinned="${ref##*@}"
  ref="${ref%@*}"
  current="$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}')"
  if [[ "$current" == "$pinned" ]]; then
    echo "ok     $ref"
  else
    echo "::error file=$file,title=Upstream base moved::$ref now points at $current but $file pins $pinned. Bump the digest in a PR (check the upstream changelog first)."
    stale=1
  fi
}

for f in "$@"; do
  while read -r ref; do
    check "$f" "$ref"
  done < <(
    {
      sed -n 's/^# *syntax=\([^[:space:]]*@sha256:[0-9a-f]*\).*/\1/p' "$f"
      # The image ref is the first token after FROM and its --flags.
      awk 'toupper($1) == "FROM" { for (i = 2; i <= NF; i++) if ($i !~ /^--/) { print $i; break } }' "$f" | grep '@sha256:' || true
    } | sort -u
  )
done

exit "$stale"
