#!/usr/bin/env bash
# One-time setup by the project owner in Google Cloud Shell. Never run in CI.
set -euo pipefail
project=house-expenses-app
number=1006077714306
pool=house-cleanup
account="house-cleanup@$project.iam.gserviceaccount.com"
repo=1503666940
workflow='gek18/House-Expenses/.github/workflows/account-cleanup.yml@refs/heads/main'

[[ "$(gcloud projects describe "$project" --format='value(projectNumber)')" == "$number" ]]
gcloud services enable iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com --project="$project"

# Fail if any dedicated identity already exists instead of trusting its bindings.
gcloud iam service-accounts create house-cleanup --project="$project"
gcloud iam roles create houseCleanup --project="$project" --title='House account cleanup' \
  --permissions='firebaseauth.users.get,datastore.databases.get,datastore.entities.get,datastore.entities.list,datastore.entities.create,datastore.entities.update,datastore.entities.delete'
gcloud iam workload-identity-pools create "$pool" --location=global --project="$project"
gcloud iam workload-identity-pools providers create-oidc github \
  --project="$project" --location=global --workload-identity-pool="$pool" \
  --issuer-uri='https://token.actions.githubusercontent.com' \
  --attribute-mapping='google.subject=assertion.sub,attribute.repository_id=assertion.repository_id' \
  --attribute-condition="assertion.repository_owner_id == '126432692' && assertion.repository_id == '$repo' && assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '$workflow' && assertion.event_name == 'schedule'"
gcloud iam service-accounts add-iam-policy-binding "$account" --project="$project" \
  --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/$number/locations/global/workloadIdentityPools/$pool/attribute.repository_id/$repo"
gcloud projects add-iam-policy-binding "$project" --condition=None \
  --member="serviceAccount:$account" --role="projects/$project/roles/houseCleanup"
