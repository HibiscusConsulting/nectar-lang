#!/usr/bin/env bash
set -euo pipefail

# Nectar Edge Runtime — deploy to the GCP Cloud Run regions in edge/regions.txt
# Usage: ./edge/deploy.sh [--build-only]
#
# Break-glass only. Production normally ships through Cloud Build: a push to
# main runs trigger `nectar-edge-on-main` (infra/cloudbuild/edge.yaml), which
# waits for Blake's approval and then rolls one image digest to every region.

PROJECT="nectar-edge"
REPO="us-central1-docker.pkg.dev/${PROJECT}/nectar-runtime"
IMAGE="${REPO}/edge:latest"
SERVICE="nectar-edge"
MEMORY="512Mi"
CPU="1"
MAX_INSTANCES="10"
MIN_INSTANCES="0"  # scale-to-zero

REGIONS=($(grep -v '^#' "$(dirname "$0")/regions.txt"))

# The compiler depends on the private honeycomb repo at ../../honeycomb;
# the Dockerfile expects a copy of it at .honeycomb/ in the build context.
HONEYCOMB="$(cd "$(dirname "$0")/../.." && pwd)/honeycomb"
[ -f "${HONEYCOMB}/Cargo.toml" ] || { echo "✗ need a honeycomb checkout at ${HONEYCOMB}"; exit 1; }
rm -rf .honeycomb && mkdir .honeycomb
(cd "${HONEYCOMB}" && git archive HEAD) | tar -x -C .honeycomb

echo "=== Building Nectar edge runtime ==="
docker build --platform linux/amd64 -t "${IMAGE}" -f edge/Dockerfile .

echo "=== Pushing to Artifact Registry ==="
docker push "${IMAGE}"

if [[ "${1:-}" == "--build-only" ]]; then
  echo "Build complete. Skipping deploy."
  exit 0
fi

echo "=== Deploying to ${#REGIONS[@]} regions ==="
for region in "${REGIONS[@]}"; do
  echo "  Deploying to ${region}..."
  gcloud run deploy "${SERVICE}" \
    --project="${PROJECT}" \
    --region="${region}" \
    --image="${IMAGE}" \
    --platform=managed \
    --memory="${MEMORY}" \
    --cpu="${CPU}" \
    --max-instances="${MAX_INSTANCES}" \
    --min-instances="${MIN_INSTANCES}" \
    --allow-unauthenticated \
    --port=8080 \
    --set-env-vars="NECTAR_REGION=${region}" \
    --quiet &
done

echo "Waiting for all deployments..."
wait
echo "=== Done. ${#REGIONS[@]} regions deployed. ==="

# Print service URLs
echo ""
echo "=== Service URLs ==="
for region in "${REGIONS[@]}"; do
  url=$(gcloud run services describe "${SERVICE}" --project="${PROJECT}" --region="${region}" --format="value(status.url)" 2>/dev/null || echo "pending")
  echo "  ${region}: ${url}"
done
