# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
#
# java-builder: the platform's build base for Java services (Maven wrapper projects).
#
# What it guarantees:
#   - Temurin JDK 21.0.13.1+2, the same build that java-runtime ships, pinned by index digest
#   - `unzip`, so ./mvnw downloads the .zip its distributionSha256Sum was computed for
#     (without unzip it silently switches to the .tar.gz and the checksum fails)
#   - Maven 3.9.16 pre-installed in the wrapper cache (~/.m2/wrapper), so ./mvnw on that
#     version needs no download; other versions fall back to Google's Maven Central mirror
#   - platform-deps:  resolve dependencies + plugins into ~/.m2 (its own cacheable layer)
#   - platform-build: mvn verify (honours SKIP_TESTS; PLATFORM_MODULE picks the module of a
#                     multi-module build), then the Spring Boot layered extract into /layers,
#                     normalised to app.jar for java-runtime
#
# Apps use it with FROM --platform=$BUILDPLATFORM: bytecode is platform-neutral, so the
# compile runs once on the build host's architecture even for a multi-arch app image.

FROM eclipse-temurin:21.0.13.1_2-jdk-noble@sha256:43151467884a80872f6b3683c08969a8d07188ce3d0c357da52bb7e931c350c1

# Pinned on purpose: when Ubuntu supersedes this version the archive drops it, the build
# fails, and the bump is a deliberate, reviewed change (ADR 0008). Logs are removed so the
# layer has no install-time timestamps (reproducible rebuilds, same digest).
ARG UNZIP_VERSION=6.0-28ubuntu4.1
RUN apt-get update \
 && apt-get install -y --no-install-recommends "unzip=${UNZIP_VERSION}" \
 && rm -rf /var/lib/apt/lists/* /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Bake the platform's Maven into the wrapper cache, so apps on this Maven version build
# without downloading Maven at all (Maven Central refuses some CI runners' IPs). The zip
# comes from Google's Maven Central mirror, pinned by checksum (the same sha256 as the
# wrapper's distributionSha256Sum). Then the real mvnw installs it, through a stand-in
# wget that serves this zip: mvnw verifies the checksum again and puts Maven exactly where
# it looks for the Maven Central URL, so no wrapper internals are reimplemented here.
# Apps on another Maven version still download theirs (with the mirror fallback).
ADD --checksum=sha256:5af3b743dd8b876b5c45da33b676251e5f1687712644abb4ee519ca56e1d89ce \
    https://maven-central.storage-download.googleapis.com/maven2/org/apache/maven/apache-maven/3.9.16/apache-maven-3.9.16-bin.zip \
    /tmp/maven-bake/apache-maven-bin.zip
COPY maven-bake/ /tmp/maven-bake/
RUN PATH="/tmp/maven-bake/bin:$PATH" /tmp/maven-bake/project/mvnw -B -q --version \
 && rm -rf /tmp/maven-bake /tmp/hsperfdata_root

COPY --chmod=0755 bin/ /usr/local/bin/
COPY lib/ /usr/local/lib/platform/
WORKDIR /src

# version/revision/created are added by CI.
LABEL org.opencontainers.image.title="java-builder" \
      org.opencontainers.image.description="Platform build base for Java services (Temurin JDK, Maven wrapper helpers)" \
      org.opencontainers.image.source="https://github.com/patricks-org/platform-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.base.name="docker.io/library/eclipse-temurin:21.0.13.1_2-jdk-noble" \
      org.opencontainers.image.base.digest="sha256:43151467884a80872f6b3683c08969a8d07188ce3d0c357da52bb7e931c350c1" \
      io.github.patricks-org.jdk.version="21.0.13.1+2"
