#!/usr/bin/env bash
# One-time Cloud Build setup for Nectar (GCP project nectar-edge). Run by
# Blake: it grants IAM and creates the trigger whose approval gate is the
# production release control, so Claude does not.
#
#   bash infra/cloudbuild/setup-nectar.sh
#
# Safe to re-run: every step checks before it acts. Needs gcloud logged in as
# an owner of nectar-edge, and gh logged in with admin on
# HibiscusConsulting/honeycomb (step 4, first run only). No browser step: the
# new triggers reuse the Cloud Build GitHub App (1st gen) that already serves
# `buildnectar-www-on-main` for HibiscusConsulting/nectar-lang.
#
# What it sets up:
#   nectar-edge-on-main             push to main (runtime files only) → nectar-edge,
#                                   every region, after Blake approves
#   buildnectar-staging-on-staging  push to staging → buildnectar-staging, no approval
#   buildnectar-www-on-main         (existing, untouched) push to main → buildnectar-www
set -euo pipefail
P=nectar-edge
AR=us-central1
OWNER=HibiscusConsulting
REPO=nectar-lang
DEPLOYER="nectar-deployer@$P.iam.gserviceaccount.com"
RUNTIME="nectar-runtime@$P.iam.gserviceaccount.com"
SECRET=honeycomb-deploy-key
APPROVER="user:blake@thepayhive.com"   # the account that approves production

echo "== 1/6 APIs"
gcloud services enable cloudbuild.googleapis.com run.googleapis.com \
  artifactregistry.googleapis.com secretmanager.googleapis.com --project $P

echo "== 2/6 Service accounts"
make_sa() {  # id display-name
  gcloud iam service-accounts describe "$1@$P.iam.gserviceaccount.com" --project $P >/dev/null 2>&1 ||
    gcloud iam service-accounts create "$1" --display-name "$2" --project $P
}
make_sa nectar-deployer "Cloud Build: build and deploy nectar-edge, buildnectar-staging"
make_sa nectar-runtime  "Cloud Run runtime: nectar-edge, buildnectar-staging (no roles)"
# nectar-runtime gets no roles at all: the edge runtime and nginx call no
# Google APIs, and Cloud Run's own service agent pulls the image.

echo "== 3/6 Deployer permissions (least privilege)"
# Deploy revisions to existing services; no setIamPolicy (run.admin) needed
# because the configs deploy with --image and never touch service IAM.
gcloud projects add-iam-policy-binding $P --member "serviceAccount:$DEPLOYER" \
  --role roles/run.developer --condition=None --quiet --format=none
gcloud projects add-iam-policy-binding $P --member "serviceAccount:$DEPLOYER" \
  --role roles/logging.logWriter --condition=None --quiet --format=none
# Push images: only to the two repositories it builds into.
for r in nectar-runtime cloud-run-source-deploy; do
  gcloud artifacts repositories add-iam-policy-binding $r --location $AR --project $P \
    --member "serviceAccount:$DEPLOYER" --role roles/artifactregistry.writer --quiet --format=none
done
# Act as the runtime account only — not every account in the project.
gcloud iam service-accounts add-iam-policy-binding "$RUNTIME" --project $P \
  --member "serviceAccount:$DEPLOYER" --role roles/iam.serviceAccountUser --quiet --format=none

echo "== 4/6 Read-only deploy key for the private honeycomb repo"
# compiler/Cargo.toml depends on ../../honeycomb (HibiscusConsulting/honeycomb,
# private). The edge build clones it with this key (infra/cloudbuild/edge.yaml).
if ! gcloud secrets describe $SECRET --project $P >/dev/null 2>&1; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  ssh-keygen -q -t ed25519 -N '' -C "nectar-edge cloud build (read-only)" -f "$tmp/key"
  gh repo deploy-key add "$tmp/key.pub" --repo $OWNER/honeycomb \
    --title "nectar-edge Cloud Build (read-only)"          # read-only: no --allow-write
  gcloud secrets create $SECRET --project $P --replication-policy automatic \
    --data-file "$tmp/key"
fi
gcloud secrets add-iam-policy-binding $SECRET --project $P \
  --member "serviceAccount:$DEPLOYER" --role roles/secretmanager.secretAccessor \
  --quiet --format=none

echo "== 5/6 Triggers (1st-gen GitHub App, global)"
exists() { gcloud builds triggers describe "$1" --project $P >/dev/null 2>&1; }
if exists nectar-edge-on-main; then echo "   nectar-edge-on-main exists"; else
  gcloud builds triggers create github --name nectar-edge-on-main --project $P \
    --repo-owner $OWNER --repo-name $REPO --branch-pattern '^main$' \
    --build-config infra/cloudbuild/edge.yaml \
    --included-files 'compiler/**,runtime/**,edge/**,Cargo.toml,Cargo.lock,infra/cloudbuild/edge.yaml' \
    --service-account "projects/$P/serviceAccounts/$DEPLOYER" \
    --require-approval \
    --description "push to main → nectar-edge (all regions), after approval"
fi
if exists buildnectar-staging-on-staging; then echo "   buildnectar-staging-on-staging exists"; else
  gcloud builds triggers create github --name buildnectar-staging-on-staging --project $P \
    --repo-owner $OWNER --repo-name $REPO --branch-pattern '^staging$' \
    --build-config infra/cloudbuild/website-staging.yaml \
    --service-account "projects/$P/serviceAccounts/$DEPLOYER" \
    --description "push to staging → buildnectar-staging"
fi
echo "   buildnectar-www-on-main left as it is"

echo "== 6/6 Who can approve production"
gcloud projects add-iam-policy-binding $P --member "$APPROVER" \
  --role roles/cloudbuild.builds.approver --condition=None --quiet --format=none
echo "   approver: $APPROVER"
echo
echo "Done. push staging → deploys buildnectar-staging. push main (runtime files)"
echo "→ nectar-edge waits for approval at"
echo "https://console.cloud.google.com/cloud-build/builds?project=$P"
echo "No staging branch yet? git push origin origin/main:refs/heads/staging"

# ── Not run by this script — separate decisions, in this order ─────────────
#
# Artifact Registry cleanup (keeps every digest serving on 2026-09-11, the
# 10 newest per package and anything tagged latest; frees ~3.0 of 3.2 GB).
# Dry run first, read what it would delete in Cloud Audit Logs, then commit:
#   for r in cloud-run-source-deploy nectar-runtime; do
#     gcloud artifacts repositories set-cleanup-policies $r --location us-central1 \
#       --project nectar-edge --policy infra/cloudbuild/registry-cleanup.json --dry-run
#   done
#   (then again with --no-dry-run)
#
# Once nectar-edge and buildnectar-staging run as nectar-runtime@, trim the
# grants that are wider than anything now needs:
#   default compute SA (227063387229-compute@): roles/storage.admin and
#     roles/artifactregistry.writer, project-wide — buildnectar-www still runs
#     as this account, and nginx needs neither
#   cloudbuild-deploy@ (website trigger): roles/storage.admin, project-wide
#     (unused: the website build logs to Cloud Logging only), and
#     roles/iam.serviceAccountUser project-wide — narrow it to the one
#     account buildnectar-www runs as before removing the project grant
