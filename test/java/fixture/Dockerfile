# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
#
# The thin app Dockerfile from ADR 0007, with the two bases as build args so CI (and local
# verification) can point it at *candidate* images before they are published.
ARG BUILDER_IMAGE
ARG RUNTIME_IMAGE

FROM --platform=$BUILDPLATFORM ${BUILDER_IMAGE} AS build
# Both bases already set these; repeating them keeps the file readable on its own (and
# hadolint DL3045 can't see a WORKDIR inherited from a base).
WORKDIR /src
COPY mvnw pom.xml ./
COPY .mvn/ .mvn/
RUN platform-deps
COPY src/ src/
ARG SKIP_TESTS=false
RUN platform-build

FROM ${RUNTIME_IMAGE}
WORKDIR /app
COPY --from=build /layers/dependencies/ ./
COPY --from=build /layers/spring-boot-loader/ ./
COPY --from=build /layers/snapshot-dependencies/ ./
COPY --from=build /layers/application/ ./
