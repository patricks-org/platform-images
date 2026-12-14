# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
#
# java-runtime: the platform's hardened runtime base for Java services.
#
# What it guarantees to every app built FROM it:
#   - distroless Java 21 (no shell, no package manager), pinned by multi-arch index digest
#   - /app exists and is root-owned: an app's `COPY` (no --chown) lands root:root, so the
#     process can read its code but never modify it
#   - numeric USER 65532:65532, so Kubernetes runAsNonRoot can verify it
#   - exec-form ENTRYPOINT: java is PID 1 and receives SIGTERM directly
#   - container-aware JVM defaults in JAVA_TOOL_OPTIONS (override via JDK_JAVA_OPTIONS)
#
# Contract for the app: put the Spring Boot layered extract (as produced by platform-build in
# java-builder) into /app, so /app/app.jar exists. No RUN here: multi-arch needs no emulation.

FROM gcr.io/distroless/java21-debian13:nonroot@sha256:249e69f52732caa6fe4d316fbad209a624ca9652f9c3f61a0dfc91105bdee0e3

# The :nonroot base already runs as 65532, so a WORKDIR there would create /app owned by
# 65532. Create it as root, then drop privileges for everything that inherits this image.
USER 0:0
WORKDIR /app
USER 65532:65532

# MaxRAMPercentage: size the heap from the container's memory limit, not the node's.
# ExitOnOutOfMemoryError: an OOM kills the JVM so Kubernetes restarts the pod, instead of a
# half-dead process that keeps passing liveness checks. JAVA_TOOL_OPTIONS is applied before
# JDK_JAVA_OPTIONS and command-line flags, so teams can override either default there.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"

EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]

# Inherited by app images; the golden path overrides source/title/base.* on every app build.
# version/revision/created are added by CI.
LABEL org.opencontainers.image.title="java-runtime" \
      org.opencontainers.image.description="Platform runtime base for Java services (distroless, non-root)" \
      org.opencontainers.image.source="https://github.com/patricks-org/platform-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.base.name="gcr.io/distroless/java21-debian13:nonroot" \
      org.opencontainers.image.base.digest="sha256:249e69f52732caa6fe4d316fbad209a624ca9652f9c3f61a0dfc91105bdee0e3" \
      io.github.patricks-org.jdk.version="21.0.13.1+2"
