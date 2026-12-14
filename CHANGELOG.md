# Changelog

Images have no SemVer. The tag scheme (`21`, `21.0.13.1`, `21.0.13.1-<YYYYMMDD>-<shortsha>`) is the version. Entries record meaningful changes: base bumps, new tools, and behaviour changes in the helper scripts.

## Unreleased

- `java-builder`: multi-module Maven projects. `platform-build` takes `PLATFORM_MODULE=<dir>` (default `.`, unchanged): it runs `./mvnw -pl <dir> -am verify` and takes the single runnable jar from `<dir>/target/`, with actionable errors for a bad value or a missing module. `platform-deps` detects an aggregator root (`<modules>`), checks every module's `pom.xml` was copied, and runs `dependency:go-offline -DexcludeReactor=true` instead of `dependency:resolve dependency:resolve-plugins`: `resolve` requires Maven to resolve each module's full dependency tree first, so a module depending on an unbuilt sibling failed looking for it in Maven Central. Single-module projects run exactly the same commands as before.
- Every published index (`java-builder`, `java-runtime`) gets a SLSA v1 build provenance attestation from this repo's `publish.yml` (Sigstore keyless, also pushed to GHCR as a referrer). The golden path verifies it instead of trusting the `org.opencontainers.image.source` label. Digests published before this change have no attestation; bump to the new ones (pipeline-lab ADR 0015).

## 21.0.13.1-20261214-2b50f77 (2026-12-14)


- `java-builder`: Maven 3.9.16 is baked into the wrapper cache, so apps on that version download no Maven. Other versions fall back from Maven Central to Google's Maven Central mirror (`MVNW_REPOURL`, checksum still verified). The fallback logs Central's HTTP status and sticks for `platform-build` via `~/.m2/wrapper/platform-repourl`. This replaces the Central-only retry. Fixes the amd64 smoke failures in runs 49216602785 and 49221386138 (ADR 0009).
- `java-builder`: dependencies fall back to the same mirror when Maven Central refuses a transfer (run 49224683153: HTTP 429). `platform_mvn` reruns with `-U` and a global settings file that mirrors `central`; `platform-build` stays on it (ADR 0010).
- `smoke.sh`: new check that `./mvnw` starts in the builder with no network.

- `java-runtime`: distroless `java21-debian13:nonroot` (Temurin 21.0.13.1+2), root-owned `/app`, `USER 65532:65532`, `ENTRYPOINT ["java","-jar","app.jar"]`, `JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"`.
- `java-builder`: `eclipse-temurin:21.0.13.1_2-jdk-noble`, `unzip=6.0-28ubuntu4.1`, and the `platform-deps` / `platform-build` helpers.
