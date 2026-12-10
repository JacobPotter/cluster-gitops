---
name: k8s-gitops-deployment
description: Use when working with Kubernetes manifests, Helm charts, ArgoCD applications, preview environments, or the CI-driven GitOps deployment flow in cluster-gitops. Covers creating previews, troubleshooting sync failures, managing chart values per environment, and understanding the release pipeline.
---
# Kubernetes GitOps Deployment Protocol

## Context
- **Repository**: [`JacobPotter/cluster-gitops`](https://github.com/JacobPotter/cluster-gitops) contains all Kubernetes manifests (as Helm charts), ArgoCD configuration, and promotion workflows.
- **Structure**: One Helm chart per workload (`apps/<name>/`, `platform/<name>/`), all built on the `charts/common` library chart. Environment differences live in `values-<env>.yaml`.
- **Deployment Engine**: App-of-Apps Helm chart in `bootstrap/` (Applications listed in `bootstrap/values.yaml`), ApplicationSet for per-PR previews (`bootstrap/files/poke-db-previews.yaml`).
- **Namespaces**: Production = `poke-db`, Preview = `poke-db-pr-<N>`.
- **Registry**: GHCR — `ghcr.io/jacobpotter/poke-db-api` and `ghcr.io/jacobpotter/poke-db-frontend`.
- **Promotion Pipeline**: Cross-repo `repository_dispatch` event (`promote-prod`) emitted by `poke-db` CI triggers `.github/workflows/promote.yml` in `cluster-gitops`.
- **Tooling**: Assume `kubectl`, `helm`, and `argocd` CLIs are installed and configured to communicate directly with the cluster and ArgoCD instance. Do not prompt for SSH credentials.

---

## Directory Structure (poke-db in `cluster-gitops`)

```
cluster-gitops/
├── .github/workflows/
│   ├── promote.yml                   # Automated production promotion via repository_dispatch
│   └── validate.yml                  # Lint and render every chart on PRs
├── charts/common/                    # Library chart: common.workload, common.httproutes, common.vault, ...
├── apps/poke-db/
│   ├── Chart.yaml                    # depends on charts/common (file://)
│   ├── values.yaml                   # Shared defaults (images, hosts, Vault secrets)
│   ├── values-prod.yaml              # Image tags pinned by CI (sha-<short>)
│   ├── values-preview.yaml           # Preview overrides (tags/host prefix set per PR by ApplicationSet)
│   └── templates/
│       ├── api.yaml                  # API ConfigMap, Deployment, Service
│       ├── frontend.yaml             # Frontend Deployment and Service (nginx)
│       ├── postgres.yaml             # CloudNativePG Cluster (prod: primary + replica; previews: 1)
│       ├── httproutes.yaml           # Envoy Gateway HTTPRoutes
│       ├── dispatcher-cronjob.yaml   # Scheduled PokeAPI refresh dispatcher (CronJob)
│       ├── dispatcher-seed-hook.yaml # ArgoCD PostSync hook: seeds empty databases
│       ├── worker.yaml               # Ingestion worker Deployment
│       ├── serviceaccount.yaml
│       └── vault.yaml                # VaultAuth + VaultStaticSecrets
├── platform/argocd/files/notifications.yaml  # Notification triggers and templates
├── platform/cloudnative-pg/          # Umbrella: CloudNativePG operator + CRDs (namespace cnpg-system)
├── platform/local-path-postgres/     # Second local-path provisioner: Postgres volumes on /home
└── bootstrap/
    ├── values.yaml                   # Applications, incl. poke-db-prod (apps/poke-db + values-prod.yaml)
    └── files/poke-db-previews.yaml   # ApplicationSet: one preview per PR labelled "preview"
```

---

## Execution Steps

### 1. Manifest Modifications — Always Edit Git-Tracked Charts

- **NEVER** run `kubectl apply` directly on the cluster for application resources.
- All changes to Deployments, Services, ConfigMaps, Secrets, CronJobs, or Jobs are made in the owning chart's `templates/` or `values*.yaml`.
- Prefer the `charts/common` helpers; add a plain template under `templates/` only when a resource does not fit them.
- Validate with `scripts/validate-charts.sh` (or `helm template` for one chart) before committing.

### 2. Values Conventions

- **`values.yaml`**: Shared defaults for every environment. Images default to `:latest`.
- **`values-prod.yaml`**: Image tags pinned to `sha-<short>` and committed by the `promote.yml` workflow upon `repository_dispatch`. **Do not manually edit image tags here** — the promotion workflow updates them.
- **`values-preview.yaml`**: Preview-only overrides. The ApplicationSet sets `api.image.tag`, `frontend.image.tag` (`pr-<N>`) and `routes.hostPrefix` (`pr-<N>.`) per PR.

### 3. ArgoCD Production Application

- The `poke-db-prod` entry in `bootstrap/values.yaml` deploys `apps/poke-db` with `values-prod.yaml` into namespace `poke-db`.
- Sync policy: `automated` with `prune: true` and `selfHeal: true`, plus a retry backoff.
- ArgoCD reconciles automatically when `promote.yml` commits new image tags to `apps/poke-db/values-prod.yaml`.

### 4. Preview Environments (Per-PR)

- `bootstrap/files/poke-db-previews.yaml` creates one ArgoCD Application per open PR in `JacobPotter/poke-db` labelled `preview`.
- Each preview gets:
  - Namespace: `poke-db-pr-<N>`
  - Images: `ghcr.io/jacobpotter/poke-db-{api,frontend}:pr-<N>`
  - Routing: HTTPRoutes `pr-<N>.poke-db.pttr-dev-lab` and `pr-<N>.poke-db.webwizardssoftware.com` on Envoy Gateway
  - Source: `cluster-gitops` `apps/poke-db` with `values-preview.yaml`
  - Own single-instance CNPG `Cluster` `postgres` (seeded by the PostSync hook)
- To create a preview: add the `preview` label to the PR in `poke-db`. ArgoCD creates the environment within ~5 minutes.
- To delete a preview: remove the `preview` label or close the PR. Then manually clean up: `kubectl delete ns poke-db-pr-<N>`.

### 5. Release Flow

1. **PR opened in `poke-db`**: CI builds and pushes `:pr-<N>` and `:sha-<short>` images to GHCR.
2. **`preview` label added**: ArgoCD ApplicationSet creates `poke-db-pr-<N>` namespace with its own stack deploying `:sha-<short>` images and routing under `pr-<N>.poke-db.pttr-dev-lab`.
3. **PR updated**: New commits push a new `:sha-<short>` image and update `head_short_sha`, automatically rolling out updated pods in the preview environment.
4. **PR merged to `main`**: `poke-db` CI pushes `:sha-<short>` and `:latest` tags, then triggers `repository_dispatch` (`promote-prod`) to `cluster-gitops`.
5. **GitOps promotion workflow**: `promote.yml` in `cluster-gitops` updates `apps/poke-db/values-prod.yaml` with the `sha-<short>` tags and commits to `main`.
6. **ArgoCD syncs**: Production automatically rolls out the new images.

**Nothing deploys from `:latest`** — it is kept only for manual and local use.

### 6. Database Refresh in Kubernetes

- **Seed hook**: `dispatcher-seed` Job (ArgoCD PostSync) runs `/app/dispatcher --all --wait --if-empty`. It skips when types and species already exist, so it is a no-op on routine syncs; otherwise the `worker` Deployment consumes the published tasks.
- **Nightly CronJob**: `dispatcher` runs at 00:00 UTC (`dispatcher.schedule`) with `concurrencyPolicy: Forbid`.
- **Manual trigger**:
  ```bash
  kubectl create job --from=cronjob/dispatcher dispatcher-manual -n poke-db
  ```

### 6a. Postgres (CloudNativePG)

- The operator runs from `platform/cloudnative-pg` (Application `cloudnative-pg`, namespace `cnpg-system`, sync wave -2).
- `apps/poke-db/templates/postgres.yaml` renders a `Cluster` named `postgres`: PG 16, database `poke` owned by role `poke`.
  - Production: `instances: 2` (one primary, one streaming replica; CNPG promotes the replica on failure).
  - Previews: `instances: 1` (`values-preview.yaml`).
  - Resources and Postgres parameters come from `postgres.resources` and `postgres.parameters`. CNPG requires string parameter values.
  - AppArmor: `postgres.podSecurityContext` sets `appArmorProfile: Unconfined` until the node's AppArmor problem is fixed; previews inherit it. Without it, Postgres dies in startup with `FATAL could not signal for checkpoint: Permission denied` (kernel: `apparmor="DENIED" operation="signal"`, also seen on `vault` and `frr-k8s`). Setting this field replaces CNPG's defaults, and the operator does not re-add `runAsNonRoot` or `fsGroup`, so keep UID, GID and `fsGroup` 26 and `runAsNonRoot` in that value.
  - Primary restarts: deleting or restarting the primary, including through a drain, can refuse new connections for about 3 minutes. The smart shutdown waits up to `smartShutdownTimeout` (180s by default) while app pools hold sessions open; in the pre-merge test, promotion came 3m18s after the request. For planned work, switch over first: `kubectl cnpg promote postgres <replica-instance>` (needs the `cnpg` plugin).
  - Storage: `postgres.storageClass: local-path-postgres` puts every instance's volume under `/home/k3s-postgres`; previews inherit it. The root disk is too small, and the Postgres image still pulls there. The class does not enforce `postgres.storageSize`, and the kubelet does not watch `/home`, so check `df -h /home` on the node yourself. `/home` can fill with no eviction or warning.
- Services: `postgres-rw` (primary; the API, the workers and the `dispatcher-seed` hook use it via `DB_HOST`), `postgres-ro` (replicas only), `postgres-r` (any instance). The `dispatcher` CronJob sees `DB_HOST` through `api-config` but gets no `DB_PASSWORD`; only the seed hook does.
- Credentials: VSO turns Vault `poke-db/postgres` into `postgres-superuser` and `poke-db/api` into `postgres-app`. Both are basic-auth Secrets with the `cnpg.io/reload` label, without which the operator does not notice a change. CNPG applies password changes itself, so these two need no `rolloutRestartTargets`. `poke-db-api-secret` and `poke-db-minio-secret` restart both `Deployment/api` and `Deployment/worker`, because both read those Secrets as env.
- **Single node**: both instances run on the one k3s node, so the replica covers pod failure, not node or disk loss. CNPG creates a PodDisruptionBudget for the primary of every `Cluster`, previews included, so a normal `kubectl drain` of the node blocks on prod and on every open preview.
  - **Production**: use `kubectl drain <node> --disable-eviction --ignore-daemonsets`, which deletes pods instead of evicting them and so bypasses all PDBs, previews included. Add `--delete-emptydir-data` if the drain asks for it. With one node, the pods stay Pending until `kubectl uncordon`. `spec.nodeMaintenanceWindow` does not help here: CNPG only removes the primary PDB when `instances` is 1.
  - **Previews**: a one-instance `Cluster` drops its PDB under `nodeMaintenanceWindow` (`inProgress: true`, with `reusePVC` left at its default of `true`). The window is per `Cluster`, so to drain without `--disable-eviction` each preview needs its own, and prod still blocks.
- **Cutover from the old Deployment**: follow the "PokeDB Postgres cutover runbook" in the README. `root-bootstrap` has no auto-sync, so the operator and `autoSync: false` on `poke-db-prod` (#111) and the `local-path-postgres` class (#112) must be live before the chart change reaches `main`; otherwise the automated prune deletes the old database. **From the moment the chart change is on `main` until the runbook's stage 3 starts, do not sync `poke-db-prod`, not even to ship an image promotion or from the UI: any sync is the cutover, with no dump taken.** Promotions do not deploy during that gap, so keep it short. Before the merge, and after stage 3 until `autoSync: false` is removed, promotions reach prod only through a manual `argocd app sync poke-db-prod`. Do not pass `--prune` or tick the UI's Prune checkbox, which has the same effect, until the runbook says so. The new cluster starts empty, and `dispatcher-seed` reseeds it from PokeAPI, so expect downtime while seeding (up to the hook's 2h deadline).

### 7. ArgoCD GitHub Notifications

- Notifications post commit status checks (`pending`, `success`, `failure`) to PRs and branch commits.
- Configured in `platform/argocd/files/notifications.yaml` with triggers for sync-running, sync-succeeded, sync-failed, and health-degraded.
- Requires a GitHub App with **Commit statuses: Read and write** permission.
- Secret `argocd-notifications-secret` in the `argocd` namespace holds the GitHub App credentials.

### 8. Diagnostics & Verification via CLI and Kubernetes MCP

Assume `kubectl` and `argocd` CLIs are configured and available in the execution environment. Leverage `kubectl`, `argocd`, and the Kubernetes MCP server (`kubernetes` toolset) for real-time cluster inspection:

```bash
# Production status & logs
kubectl get all -n poke-db
kubectl rollout status deployment/api -n poke-db
kubectl logs -n poke-db -l app=api -f
kubectl logs -n poke-db job/dispatcher-seed     # only during the run or after a failure; the Job is deleted on success

# Postgres (CloudNativePG)
kubectl get cluster -n poke-db                    # ready instances, current primary
kubectl get pods -n poke-db -L cnpg.io/instanceRole  # one primary, one replica
kubectl describe cluster postgres -n poke-db
kubectl get svc -n poke-db postgres-rw postgres-ro postgres-r
kubectl logs -n cnpg-system deploy/cloudnative-pg -f

# ArgoCD Application status
argocd app get poke-db-prod
argocd app sync poke-db-prod
argocd appset get poke-db-previews
argocd app list | grep poke-db-pr-

# Notifications controller
kubectl logs -n argocd -l app.kubernetes.io/name=argocd-notifications-controller -f
```

**Using Kubernetes MCP:**
- Read pod logs and container restart reasons for failed deployments or PostSync seed jobs.
- Inspect live manifests and diff applied cluster state against `helm template` output from `cluster-gitops`.
- Inspect ArgoCD Application status conditions (`Synced`, `Healthy`, `Degraded`, `Progressing`).

### 9. Namespace Safety & Finalizer Management

- Always specify the target namespace explicitly (`-n poke-db`, `-n poke-db-pr-<N>`) in all commands and MCP queries to avoid modifying or reading the wrong environment.
- If an ephemeral preview namespace (e.g. `poke-db-pr-<N>`) is stuck in `Terminating`, check for hanging finalizers on custom resources (including the CNPG `Cluster`) or PVCs before attempting raw metadata patching. The operator in `cnpg-system` must be running to clean up `Cluster` resources.

---

## Key Constraints

- **Assume `kubectl` and `argocd` are configured** — Assume `kubectl` and `argocd` CLI tools are directly available and connected to the cluster. Do not require SSH sessions or request SSH credentials.
- **Never manually edit image tags in `apps/poke-db/values-prod.yaml`** — the `promote.yml` workflow manages them.
- **Never use `:latest` for production** — only `sha-<short>` tags are deployed.
- **`values.yaml` images use `:latest`** — `values-prod.yaml` and the preview ApplicationSet override them with specific tags.
- **The refresh binary is bundled in the API image** — both `poke-api` and `refresh-db` are built in the same Dockerfile (`../../../../poke-db/api/Dockerfile`).
- **Postgres is operator-managed** — never add a Postgres Deployment, PVC or Service to `apps/poke-db`; change the CNPG `Cluster` through `postgres.*` values. The `wait-for-postgres` init containers wait for `postgres-rw` with `pg_isready` from the CNPG image.
