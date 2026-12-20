# Spark account cleanup

GitHub Actions schedules this worker every Sunday at 00:17 UTC (03:17 Türkiye).
The app queues a request under the
authenticated UID and then deletes the Firebase Auth account. The worker
requires an explicit Auth user-not-found response before touching Firestore
membership or expenses. It never deletes an Auth account.

## Activation

1. Deploy the Firestore indexes and rules after approval. Wait for both
   collection-group indexes to become ready. Ensure clients understand
   the preserved participant ordering before allowing deletion.
2. Review and upload only `setup-oidc.sh` to Google Cloud Shell. As project
   owner run `bash setup-oidc.sh` once. It creates a dedicated identity,
   custom role, and GitHub trust limited to this repository's scheduled
   workflow on main. Never upload a service account key. If creation fails
   inspect the existing resources before resuming. Firestore IAM access
   bypasses rules and spans the database. Protect changes to main, the
   workflow, worker and lockfile. The role cannot delete Auth accounts.
3. Only after setup, create the Actions repository variable
   `ACCOUNT_CLEANUP_ENABLED` with value `true`. Remove it to skip future runs.
   Check Actions for failures and skipped runs. With no successful worker,
   requests remain queued and other residents may still see the name.

Each pass checks pending requests and expired blocks. A failed pass exits
nonzero and unfinished work stays queued for the next scheduled run. Requests
older than 24 hours for accounts still present are discarded. A completed
cleanup removes its private alias seed immediately. The first subsequent
pass after two hours removes the session block, normally a week later. Do not delete
incomplete blocks or reuse deleted UIDs. Direct Auth deletions outside this
app do not enqueue cleanup requests.

## Local integration only

Use Node.js 22 and run `npm ci --ignore-scripts` in this directory.
Use the same project ID for both emulators. In a separate PowerShell session
set `$env:FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099'` and
`$env:FIRESTORE_EMULATOR_HOST='127.0.0.1:8180'`, then run `npm start`
without the production option. Neither emulator is started by this worker.
