# platform-images

Platform-owned base images for golden-path services. App teams build `FROM` these images, pinned by digest, and keep only a thin Dockerfile. The platform owns the JDK, the build helpers and the runtime hardening. Design: pipeline-lab ADRs 0007 and 0008.

| Image | Base (pinned by digest) | Provides |
|---|---|---|
| `ghcr.io/patricks-org/java-builder` | `eclipse-temurin:21.0.13.1_2-jdk-noble` | Temurin JDK, `unzip` (so `./mvnw` verifies its `.zip`), **Maven 3.9.16 pre-installed in the wrapper cache**, `platform-deps`, `platform-build` (single- or multi-module) |
| `ghcr.io/patricks-org/java-runtime` | `gcr.io/distroless/java21-debian13:nonroot` | root-owned `/app`, `USER 65532:65532`, exec `ENTRYPOINT ["java","-jar","app.jar"]`, `JAVA_TOOL_OPTIONS` defaults |

Both images carry `io.github.patricks-org.jdk.version` (e.g. `21.0.13.1+2`). The golden path checks it against the app's `mise.toml` pin.

## Using them

Every published index carries SLSA build provenance signed by this repo's `publish.yml`; the golden path refuses bases without it. Check one yourself:

```sh
gh attestation verify oci://ghcr.io/patricks-org/java-runtime@sha256:<index digest> --bundle-from-oci \
  --owner patricks-org --signer-workflow patricks-org/platform-images/.github/workflows/publish.yml \
  --source-ref refs/heads/main
```

```dockerfile
# syntax=docker/dockerfile:1@sha256:...
FROM --platform=$BUILDPLATFORM ghcr.io/patricks-org/java-builder:21@sha256:<index digest> AS build
WORKDIR /src
COPY mvnw pom.xml ./
COPY .mvn/ .mvn/
RUN platform-deps
COPY src/ src/
ARG SKIP_TESTS=false
RUN platform-build

FROM ghcr.io/patricks-org/java-runtime:21@sha256:<index digest>
WORKDIR /app
COPY --from=build /layers/dependencies/ ./
COPY --from=build /layers/spring-boot-loader/ ./
COPY --from=build /layers/snapshot-dependencies/ ./
COPY --from=build /layers/application/ ./
```

- **`platform-deps`** resolves dependencies and plugins into `~/.m2` as a separate, cacheable layer. It needs only `mvnw`, `.mvn/` and `pom.xml` (for a multi-module project, every module's `pom.xml` too; see below).
- **Maven itself:** apps whose wrapper pins Maven 3.9.16 from Maven Central download no Maven at all, because it's baked in. Other versions are downloaded by `platform-deps`. If Maven Central refuses the download, it falls back to Google's Maven Central mirror; the wrapper still verifies `distributionSha256Sum`. Dependencies come from Maven Central too. If Central refuses a transfer (403/429/5xx), `platform-deps`/`platform-build` retry once through the mirror (settings file `~/.m2/platform-mirror-settings.xml`, mirror id `central`) and stay on it. A real "not found" fails at once. See pipeline-lab ADRs 0009 and 0010.
- **`platform-build`** runs `./mvnw verify`, which runs the tests unless `SKIP_TESTS=true`. It then writes the Spring Boot layered extract to `/layers`, always naming the jar `app.jar`. It needs exactly one application jar in `target/` (in `<module>/target/` for a multi-module project).
- **Multi-module projects.** Copy the root `pom.xml` and each module's `pom.xml` before `RUN platform-deps`, then the module sources, and set `PLATFORM_MODULE` to the directory of the module that builds the Spring Boot jar (the only one with `spring-boot-maven-plugin`). `platform-build` then runs `./mvnw -pl <module> -am verify`, so the modules it depends on are built and tested too, and takes the jar from `<module>/target/`. `PLATFORM_MODULE` must be a relative path inside the project, without `..`. The default `.` is the single-module build above. When the root `pom.xml` lists `<modules>`, `platform-deps` runs `dependency:go-offline` (which skips the project's own modules) instead of `dependency:resolve`, which would look for unbuilt sibling modules in Maven Central and fail.

  ```dockerfile
  COPY mvnw pom.xml ./
  COPY .mvn/ .mvn/
  COPY greeting/pom.xml greeting/
  COPY app/pom.xml app/
  RUN platform-deps
  COPY greeting/src/ greeting/src/
  COPY app/src/ app/src/
  ENV PLATFORM_MODULE=app
  ARG SKIP_TESTS=false
  RUN platform-build
  ```
- **Don't add `--chown`** to the `COPY`s. App files stay `root:root`, so UID 65532 can read its code but not change it.
- **JVM options.** The runtime sets `JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"`. To override a default, use `JDK_JAVA_OPTIONS`, which is applied after it and so wins.

## Tags

Each image gets `21` and `21.0.13.1`, both moving, plus `21.0.13.1-<YYYYMMDD>-<shortsha>`, which is immutable (the date is the commit date). **Deploy and build `FROM` by digest.** Tags are for humans and update bots. Builds are reproducible (`SOURCE_DATE_EPOCH` = commit time, `rewrite-timestamp`, and every file's mtime set to the commit time), so rebuilding an unchanged commit gives the same digest, on CI or on a laptop.

### Reproducing a published image

You can check that a published image was built from its commit. Rebuild one architecture from a `git archive` of that commit (which stamps every file with the commit time), using the labels CI adds, and compare digests:

```bash
sha=<full commit sha>; image=java-runtime; arch=arm64
dir="$(mktemp -d)"; git archive "$sha" images | tar -x -C "$dir"
export SOURCE_DATE_EPOCH="$(git log -1 --format=%ct "$sha")"
docker buildx create --name repro --driver docker-container
docker buildx build --builder repro --platform "linux/$arch" --provenance=false --sbom=false \
  --label org.opencontainers.image.version=<immutable tag> \
  --label org.opencontainers.image.revision="$sha" \
  --label org.opencontainers.image.created="$(TZ=UTC date -r "$SOURCE_DATE_EPOCH" +%Y-%m-%dT%H:%M:%SZ)" \
  --output "type=oci,dest=$dir/out,tar=false,rewrite-timestamp=true" "$dir/images/$image"
jq -r '.manifests[0].digest' "$dir/out/index.json"   # equals the $arch entry of the published index
docker buildx rm repro
```

Verified on 2026-12-14 for both images at `312928b` (arm64, macOS rebuild against GHCR). One gotcha: building from a working copy instead differs. `rewrite-timestamp` only clamps mtimes *newer* than the epoch, so a file older than the commit keeps its own mtime in a `COPY` layer.

## Local verification

```bash
docker run -d --rm -p 5001:5000 --name lab-registry registry@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373
export SOURCE_DATE_EPOCH="$(git log -1 --format=%ct)"
for i in java-runtime java-builder; do
  docker buildx build --platform linux/amd64,linux/arm64 --provenance=false \
    --output "type=image,name=localhost:5001/$i:dev,push=true,rewrite-timestamp=true" "images/$i"
done
test/java/smoke.sh localhost:5001/java-builder:dev localhost:5001/java-runtime:dev
```

The quickest check is the one CI runs on each architecture. Load single-arch candidates and smoke-test them:

```bash
for k in runtime builder; do
  docker buildx build --output "type=docker,name=local/java-${k}:candidate" "images/java-${k}"
done
test/java/smoke.sh local/java-builder:candidate local/java-runtime:candidate   # SMOKE_BUILDER=<docker-driver builder>, default "default"
```

`test/java/smoke.sh` checks the image structure: user, workdir, entrypoint, root-owned `/app`, the JDK label against `java -version`, builder/runtime JDK parity, and the helpers. It then builds `test/java/fixture` (a minimal Spring Boot service) on the candidates and checks readiness, the process UID and `app.jar` ownership.

## CI

- **`publish.yml`:** builds natively per arch (`ubuntu-24.04`, `ubuntu-24.04-arm`) and smoke-tests every leg. On `main`, it pushes by digest, tests those digests, and then tags multi-arch indexes. The weekly run (Monday 10:00 America/Chicago) adds `scripts/check-upstream.sh`, which fails when a pinned upstream digest has moved.
- **`self-test.yml`:** runs actionlint, hadolint and shellcheck.
