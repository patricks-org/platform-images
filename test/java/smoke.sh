#!/usr/bin/env bash
# Smoke-test a candidate java-builder / java-runtime pair on this machine's architecture:
# image structure checks, then the fixture service built on both and probed over HTTP.
#
#   test/java/smoke.sh <builder-ref> <runtime-ref>
#
# Refs can be local tags (PR builds) or registry digests (publish builds). The fixture is
# built with BuildKit's docker driver so FROM can see locally loaded candidates; set
# SMOKE_BUILDER if your docker-driver builder isn't called "default".
set -euo pipefail

builder_ref="${1:?usage: smoke.sh <builder-ref> <runtime-ref>}"
runtime_ref="${2:?usage: smoke.sh <builder-ref> <runtime-ref>}"
here="$(cd "$(dirname "$0")" && pwd)"
label=io.github.patricks-org.jdk.version
fixture_tag="local/java-fixture:smoke-$$"
container="java-fixture-smoke-$$"
failures=0

fail() {
  echo "::error title=smoke test::$*"
  failures=$((failures + 1))
}
pass() { echo "ok   $*"; }
check() { # check <description> <failure message> <command...>
  local desc="$1" msg="$2"
  shift 2
  if "$@"; then pass "$desc"; else fail "$msg"; fi
}
cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  docker image rm -f "$fixture_tag" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Make sure both refs are present locally (a no-op for loaded tags).
for ref in "$builder_ref" "$runtime_ref"; do
  docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
done

jdk_of() { docker run --rm --entrypoint java "$1" -version 2>&1 | sed -n 's/.*Temurin-\([0-9.+]*\).*/\1/p' | head -1; }
label_of() { docker image inspect "$1" --format "{{ index .Config.Labels \"$label\" }}"; }
owner_of() { # owner_of <image> <path in tar listing, e.g. app/>
  local c owner
  c="$(docker create "$1")"
  # Numeric uid/gid either way: GNU tar prints "0/0" in one column, bsdtar (macOS) prints
  # "0 0" in two.
  owner="$(docker export "$c" | tar --numeric-owner -tvf - |
    awk -v p="$2" '$NF == p { if ($2 ~ /\//) print $2; else print $3 "/" $4 }')"
  docker rm "$c" >/dev/null
  echo "$owner"
}
is_root() { [[ "$1" == "0/0" || "$1" == "root/root" ]]; }

echo "--- java-runtime: $runtime_ref"
user="$(docker image inspect "$runtime_ref" --format '{{.Config.User}}')"
check "USER is 65532:65532" "runtime USER is '$user', expected 65532:65532" [ "$user" = "65532:65532" ]
wd="$(docker image inspect "$runtime_ref" --format '{{.Config.WorkingDir}}')"
check "WORKDIR is /app" "runtime WORKDIR is '$wd', expected /app" [ "$wd" = "/app" ]
ep="$(docker image inspect "$runtime_ref" --format '{{json .Config.Entrypoint}}')"
check "ENTRYPOINT is exec-form java -jar app.jar" "runtime ENTRYPOINT is $ep" [ "$ep" = '["java","-jar","app.jar"]' ]
owner="$(owner_of "$runtime_ref" app/)"
check "/app is root-owned" "/app owner is '$owner', expected root" is_root "$owner"
rt_label="$(label_of "$runtime_ref")"
rt_java="$(jdk_of "$runtime_ref")"
check "JDK $rt_java matches its label" "runtime label $label='$rt_label' but java reports '$rt_java'" \
  [ -n "$rt_label" -a "$rt_label" = "$rt_java" ]

echo "--- java-builder: $builder_ref"
b_label="$(label_of "$builder_ref")"
b_java="$(jdk_of "$builder_ref")"
check "JDK $b_java matches its label" "builder label $label='$b_label' but java reports '$b_java'" \
  [ -n "$b_label" -a "$b_label" = "$b_java" ]
check "builder and runtime ship the same JDK" "builder JDK '$b_label' != runtime JDK '$rt_label'" \
  [ "$b_label" = "$rt_label" ]
check "unzip and platform-* helpers present" "builder is missing unzip or the platform-deps / platform-build helpers" \
  docker run --rm "$builder_ref" sh -c 'command -v unzip >/dev/null && test -x /usr/local/bin/platform-deps && test -x /usr/local/bin/platform-build'
# The fixture's wrapper pins the platform Maven version from Maven Central, so with no network
# at all ./mvnw must still start: proof the baked install sits where the wrapper looks.
check "Maven baked in (./mvnw starts with no network)" "builder has no Maven install for the fixture's wrapper URL; ./mvnw would download it" \
  docker run --rm --network none -v "$here/fixture:/w:ro" -w /w "$builder_ref" sh -c "./mvnw -B -q --version >/dev/null"

echo "--- fixture service"
# Quiet on success, the full build log on failure: the cause (a Maven download error, a
# red fixture test) lives in the RUN step's output, not in buildx's one-line summary.
build_log="$(mktemp)"
if ! docker buildx build --builder "${SMOKE_BUILDER:-default}" --load --progress=plain \
  --build-arg BUILDER_IMAGE="$builder_ref" --build-arg RUNTIME_IMAGE="$runtime_ref" \
  -t "$fixture_tag" "$here/fixture" >"$build_log" 2>&1; then
  fail "fixture build failed on the candidate images; build log follows"
  echo "::group::fixture build log"
  cat "$build_log"
  echo "::endgroup::"
  rm -f "$build_log"
  exit 1
fi
rm -f "$build_log"
pass "fixture built (its tests ran inside platform-build)"
docker run -d --name "$container" -p 127.0.0.1::8080 "$fixture_tag" >/dev/null
port="$(docker port "$container" 8080/tcp | head -1 | sed 's/.*://')"
ready=""
for _ in $(seq 1 60); do
  ready="$(curl -fs "http://127.0.0.1:$port/actuator/health/readiness" || true)"
  [[ "$ready" == *'"UP"'* ]] && break
  sleep 1
done
if [[ "$ready" == *'"UP"'* ]]; then
  pass "readiness UP"
else
  fail "fixture readiness never reported UP"
  docker logs "$container" 2>&1 | tail -30
fi
uid="$(docker top "$container" -o pid,uid | awk 'NR == 2 { print $2 }')"
check "process runs as UID 65532" "fixture process UID is '$uid', expected 65532" [ "$uid" = "65532" ]
jar_owner="$(owner_of "$fixture_tag" app/app.jar)"
check "/app/app.jar is root-owned" "/app/app.jar owner is '$jar_owner', expected root" is_root "$jar_owner"

if ((failures > 0)); then
  echo "$failures smoke check(s) failed" >&2
  exit 1
fi
echo "all smoke checks passed"
