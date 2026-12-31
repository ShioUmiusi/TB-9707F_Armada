#!/usr/bin/env bash
set -euo pipefail

readonly IMAGE_REPOSITORY="ghcr.io/shioumiusi/tb-9707f_armada"
readonly PUBLIC_KEY="overlay/usr/share/tb9707f/ota.pub"
readonly PROMOTED_TAG="latest"

die() {
  printf '::error::%s\n' "$*" >&2
  exit 1
}

require_value() {
  local name="$1"
  if [[ -z "${!name:-}" ]]; then
    die "${name} is required"
  fi
}

retry() {
  local attempts="$1"
  shift
  local attempt=1
  until "$@"; do
    if (( attempt >= attempts )); then
      return 1
    fi
    sleep 15
    attempt=$((attempt + 1))
  done
}

[[ "${GITHUB_ACTIONS:-}" == "true" ]] || die "This publisher only runs in GitHub Actions"
[[ "${GITHUB_REPOSITORY:-}" == "ShioUmiusi/TB-9707F_Armada" ]] || die "Unexpected repository: ${GITHUB_REPOSITORY:-}"
[[ "${GITHUB_REF:-}" == "refs/heads/main" ]] || die "Publishing is restricted to refs/heads/main"
[[ "${CI_REF_PROTECTED:-}" == "true" ]] || die "Publishing requires a protected main branch"
case "${GITHUB_EVENT_NAME:-}" in
  push|workflow_dispatch) ;;
  *) die "Unsupported workflow event: ${GITHUB_EVENT_NAME:-}" ;;
esac
[[ "${GITHUB_SHA:-}" =~ ^[0-9a-f]{40}$ ]] || die "GITHUB_SHA is invalid"
[[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ ]] || die "GITHUB_RUN_ID is invalid"
[[ "${GITHUB_RUN_ATTEMPT:-}" =~ ^[0-9]+$ ]] || die "GITHUB_RUN_ATTEMPT is invalid"
require_value GITHUB_ACTOR
require_value GHCR_TOKEN
require_value COSIGN_PRIVATE_KEY

export COSIGN_EXPERIMENTAL=false
export COSIGN_PASSWORD="${COSIGN_PASSWORD:-}"

workspace="${GITHUB_WORKSPACE:-$(pwd)}"
cd "${workspace}" || die "Cannot enter workspace: ${workspace}"

[[ "$(uname -m)" == "aarch64" ]] || die "This workflow must run natively on ARM64"
for tool in podman skopeo cosign jq sha256sum; do
  command -v "${tool}" >/dev/null 2>&1 || die "Required tool not found: ${tool}"
done

[[ -s Containerfile ]] || die "Containerfile is missing or empty"
[[ -s "${PUBLIC_KEY}" ]] || die "Signing public key is missing or empty: ${PUBLIC_KEY}"

candidate_tag="candidate-${GITHUB_SHA}-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
[[ "${candidate_tag}" =~ ^[a-z0-9][a-z0-9._-]{0,127}$ ]] || die "Invalid candidate tag"

local_image="localhost/tb-9707f_armada:${GITHUB_SHA}"
candidate_ref="${IMAGE_REPOSITORY}:${candidate_tag}"
promoted_ref="${IMAGE_REPOSITORY}:${PROMOTED_TAG}"

podman build --format oci --platform linux/arm64 -f Containerfile -t "${local_image}" .

built_platform="$(
  podman image inspect "${local_image}" |
    jq -er '.[0].Os + "/" + .[0].Architecture'
)"
[[ "${built_platform}" == "linux/arm64" ]] || die "Built image platform is ${built_platform}, expected linux/arm64"

printf '%s' "${GHCR_TOKEN}" | podman login ghcr.io --username "${GITHUB_ACTOR}" --password-stdin
printf '%s' "${GHCR_TOKEN}" | skopeo login ghcr.io --username "${GITHUB_ACTOR}" --password-stdin
printf '%s' "${GHCR_TOKEN}" | cosign login ghcr.io --username "${GITHUB_ACTOR}" --password-stdin

digest_file="${RUNNER_TEMP:-/tmp}/tb9707f-ota-digest"
rm -f "${digest_file}"
retry 3 podman push --digestfile "${digest_file}" "${local_image}" "docker://${candidate_ref}"
digest="$(<"${digest_file}")"
[[ "${digest}" =~ ^sha256:[a-f0-9]{64}$ ]] || die "Registry returned an invalid digest: ${digest}"

manifest_file="${RUNNER_TEMP:-/tmp}/tb9707f-ota-manifest.json"
skopeo inspect --raw "docker://${candidate_ref}" >"${manifest_file}"
remote_digest="sha256:$(sha256sum "${manifest_file}" | cut -d' ' -f1)"
[[ "${remote_digest}" == "${digest}" ]] || die "Candidate tag resolves to ${remote_digest}, expected ${digest}"

remote_platform="$(skopeo inspect --format '{{.Os}}/{{.Architecture}}' "docker://${candidate_ref}")"
[[ "${remote_platform}" == "linux/arm64" ]] || die "Published image platform is ${remote_platform}, expected linux/arm64"

media_type="$(jq -er '.mediaType' "${manifest_file}")" || die "Registry manifest has no mediaType"
case "${media_type}" in
  application/vnd.oci.image.manifest.v1+json)
    jq -e '.config.mediaType == "application/vnd.oci.image.config.v1+json"' "${manifest_file}" >/dev/null ||
      die "OCI image has an unexpected config media type"
    ;;
  application/vnd.oci.image.index.v1+json)
    jq -e '
      (.manifests | length) == 1 and
      .manifests[0].platform.os == "linux" and
      .manifests[0].platform.architecture == "arm64"
    ' "${manifest_file}" >/dev/null ||
      die "OCI index is not a single linux/arm64 image"
    ;;
  *)
    die "Registry manifest is not OCI: ${media_type}"
    ;;
esac

digest_ref="${IMAGE_REPOSITORY}@${digest}"
cosign sign -y --new-bundle-format=false --key env://COSIGN_PRIVATE_KEY "${digest_ref}"
cosign verify --key "${PUBLIC_KEY}" "${digest_ref}" >/dev/null

retry 3 skopeo copy --all --preserve-digests "docker://${digest_ref}" "docker://${promoted_ref}"

skopeo inspect --raw "docker://${promoted_ref}" >"${manifest_file}"
promoted_digest="sha256:$(sha256sum "${manifest_file}" | cut -d' ' -f1)"
[[ "${promoted_digest}" == "${digest}" ]] || die "${promoted_ref} resolves to ${promoted_digest}, expected ${digest}"
cosign verify --key "${PUBLIC_KEY}" "${IMAGE_REPOSITORY}@${promoted_digest}" >/dev/null

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    printf 'digest=%s\n' "${digest}"
    printf 'candidate_ref=%s\n' "${candidate_ref}"
    printf 'promoted_ref=%s\n' "${promoted_ref}"
  } >>"${GITHUB_OUTPUT}"
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    printf '### Verified ARM64 OCI image promoted\n\n'
    printf -- '- Candidate: %s%s%s\n' '`' "${candidate_ref}" '`'
    printf -- '- Promoted: %s%s%s\n' '`' "${promoted_ref}" '`'
    printf -- '- Digest: %s%s%s\n' '`' "${digest}" '`'
  } >>"${GITHUB_STEP_SUMMARY}"
fi

printf 'Promoted %s@%s\n' "${IMAGE_REPOSITORY}" "${digest}"
