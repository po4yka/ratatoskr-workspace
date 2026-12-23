# The self-test fixture of `.github/workflows/reusable-release-artifact.yml`.
#
# It has the same `export` stage contract as a service repository's Dockerfile, and exports one real
# aarch64 binary linked against Debian 12's glibc, so the workflow's build, check and SBOM steps run
# end to end in seconds. `ci.yml` calls the workflow with `publish: false`, so nothing is pushed.
FROM debian:12-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS builder
RUN cp /bin/true /fixture-ok

FROM scratch AS export
COPY --from=builder /fixture-ok /
