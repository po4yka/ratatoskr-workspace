# The self-test fixture of `.github/workflows/reusable-release-artifact.yml`.
#
# It has the same `export` stage contract as a service repository's Dockerfile, and exports one real
# aarch64 binary linked against Debian 12's glibc, so the workflow's build, check and SBOM steps run
# end to end in seconds. `ci.yml` calls the workflow with `publish: false`, so nothing is pushed.
FROM debian:12-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS builder
RUN cp /bin/true /fixture-ok

FROM scratch AS export
COPY --from=builder /fixture-ok /
