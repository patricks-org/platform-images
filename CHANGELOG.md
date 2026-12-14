# Changelog

Images have no SemVer. The tag scheme (`21`, `21.0.13.1`, `21.0.13.1-<YYYYMMDD>-<shortsha>`) is the version. Entries record meaningful changes: base bumps, new tools, and behaviour changes in the helper scripts.

## Unreleased

- `java-builder`: `platform-deps` fetches Maven through the wrapper with up to 3 attempts and backoff before resolving dependencies. This fixes the transient amd64 smoke-test failure in run 49216602785.

- `java-runtime`: distroless `java21-debian13:nonroot` (Temurin 21.0.13.1+2), root-owned `/app`, `USER 65532:65532`, `ENTRYPOINT ["java","-jar","app.jar"]`, `JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"`.
- `java-builder`: `eclipse-temurin:21.0.13.1_2-jdk-noble`, `unzip=6.0-28ubuntu4.1`, and the `platform-deps` / `platform-build` helpers.
