# shellcheck shell=sh
# Shared by platform-deps and platform-build: make sure the Maven wrapper's Maven is
# installed, falling back from Maven Central to Google's Maven Central mirror.
#
# Why: the wrapper downloads Maven with one wget and no retries, and Maven Central refuses
# some CI egress IPs outright (seen as instant, repeated failures on GitHub's amd64
# runners). The mirror serves byte-identical files and the wrapper still verifies
# distributionSha256Sum, so the source changes and the integrity check does not.
#
# The wrapper names its install directory after the download URL, so once the mirror was
# used, every later ./mvnw call must use it too. A marker file in ~/.m2/wrapper carries that
# choice to later RUN steps (platform-build runs in a separate layer).

PLATFORM_MAVEN_MIRROR="${PLATFORM_MAVEN_MIRROR:-https://maven-central.storage-download.googleapis.com/maven2}"
platform_marker="${MAVEN_USER_HOME:-$HOME/.m2}/wrapper/platform-repourl"

# Keep using the mirror if an earlier step installed Maven from it.
platform_use_recorded_repourl() {
  if [ -f "$platform_marker" ]; then
    MVNW_REPOURL="$(cat "$platform_marker")"
    export MVNW_REPOURL
  fi
}

# The wrapper downloads quietly, so ask once more and print just the HTTP status line.
platform_report_status() {
  status="$(wget --spider --server-response --tries=1 --timeout=20 "$1" 2>&1 | awk '/^ *HTTP\// { s = $0 } END { print s }')"
  echo "platform: $1 answered: ${status:-no HTTP response (DNS/TCP/TLS failure)}" >&2
}

platform_ensure_maven() {
  platform_use_recorded_repourl
  # Already installed (baked into java-builder for its Maven version) or downloads fine.
  if ./mvnw -B -q --version >/dev/null; then return 0; fi

  url="$(sed -n 's/^distributionUrl=//p' .mvn/wrapper/maven-wrapper.properties | tr -d '[:space:]')"
  platform_report_status "$url"
  for attempt in 2 3; do
    delay=$(((attempt - 1) * ${PLATFORM_RETRY_DELAY:-10}))
    echo "platform: fetching Maven from the mirror $PLATFORM_MAVEN_MIRROR in ${delay}s (attempt $attempt/3)" >&2
    sleep "$delay"
    if MVNW_REPOURL="$PLATFORM_MAVEN_MIRROR" ./mvnw -B -q --version >/dev/null; then
      mkdir -p "${platform_marker%/*}"
      echo "$PLATFORM_MAVEN_MIRROR" >"$platform_marker"
      MVNW_REPOURL="$PLATFORM_MAVEN_MIRROR"
      export MVNW_REPOURL
      echo "platform: Maven installed from the mirror (checksum verified by the wrapper)" >&2
      return 0
    fi
  done
  echo "platform: could not install Maven from Maven Central or its mirror after 3 attempts." >&2
  echo "  Check distributionUrl in .mvn/wrapper/maven-wrapper.properties, https://status.maven.org" >&2
  return 1
}

# --- Dependencies -------------------------------------------------------------------------
# Maven Central also rate-limits dependency downloads from CI IPs (HTTP 429 on the first
# POM, run 49224683153). platform_mvn runs ./mvnw; if Central refused a transfer, it reruns
# with a global settings file that mirrors `central` to the same mirror, then keeps that for
# later calls (platform-build) through a marker. The mirror entry's id is `central`, so
# artifacts cached from either source count as coming from central: nothing re-downloads.
# MAVEN_ARGS (read by Maven 3.9+) carries -gs, so user settings.xml still applies on top.
platform_settings="$HOME/.m2/platform-mirror-settings.xml"

platform_use_mirror_settings() {
  mkdir -p "${platform_settings%/*}"
  cat >"$platform_settings" <<XML
<settings>
  <mirrors>
    <!-- Written by java-builder's platform helpers after Maven Central refused a download. -->
    <mirror>
      <id>central</id>
      <mirrorOf>central</mirrorOf>
      <url>$PLATFORM_MAVEN_MIRROR</url>
    </mirror>
  </mirrors>
</settings>
XML
  MAVEN_ARGS="${MAVEN_ARGS:+$MAVEN_ARGS }-gs $platform_settings"
  export MAVEN_ARGS
}

platform_mvn() {
  if [ -f "$platform_settings" ]; then
    platform_use_mirror_settings
    ./mvnw "$@"
    return
  fi
  log="$(mktemp)"
  rc_file="$(mktemp)"
  # "|| rc=$?" keeps set -e from ending the group before the status is saved.
  { rc=0; ./mvnw "$@" 2>&1 || rc=$?; echo "$rc" >"$rc_file"; } | tee "$log"
  rc="$(cat "$rc_file")"
  if [ "$rc" -ne 0 ] && grep -q 'from/to central (https://repo.maven.apache.org' "$log"; then
    refusal="$(grep -o 'status code: [0-9]*' "$log" | head -1)"
    echo "platform: Maven Central refused a download (${refusal:-no HTTP status}); retrying with the mirror $PLATFORM_MAVEN_MIRROR" >&2
    rm -f "$log" "$rc_file"
    platform_use_mirror_settings
    # -U: ignore failures Central left cached in the local repository.
    ./mvnw -U "$@"
    return
  fi
  rm -f "$log" "$rc_file"
  return "$rc"
}
