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
│       ├── postgres.yaml             # Postgres ConfigMap, PVC, Deployment, Service
│       ├── httproutes.yaml           # Envoy Gateway HTTPRoutes
│       ├── refresh-db-cronjob.yaml   # Nightly PokeAPI refresh (CronJob)
│       ├── refresh-db-seed-hook.yaml # ArgoCD PostSync hook: seeds empty databases
│       ├── serviceaccount.yaml
│       └── vault.yaml                # VaultAuth + VaultStaticSecrets
├── platform/argocd/files/notifications.yaml  # Notification triggers and templates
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
  - Own Postgres instance (seeded by the PostSync hook)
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

- **Seed hook**: `refresh-db-seed` Job (ArgoCD PostSync) runs `/app/refresh-db -if-empty`. It checks if `move_types` table has rows; if so, it skips. This is a no-op on routine syncs.
- **Nightly CronJob**: `refresh-db` runs at 00:00 UTC with `concurrencyPolicy: Forbid`.
- **Manual trigger**:
  ```bash
  kubectl create job --from=cronjob/refresh-db refresh-db-manual -n poke-db
  ```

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
kubectl logs -n poke-db job/refresh-db-seed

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
- If an ephemeral preview namespace (e.g. `poke-db-pr-<N>`) is stuck in `Terminating`, check for hanging finalizers on custom resources or PVCs before attempting raw metadata patching.

---

## Key Constraints

- **Assume `kubectl` and `argocd` are configured** — Assume `kubectl` and `argocd` CLI tools are directly available and connected to the cluster. Do not require SSH sessions or request SSH credentials.
- **Never manually edit image tags in `apps/poke-db/values-prod.yaml`** — the `promote.yml` workflow manages them.
- **Never use `:latest` for production** — only `sha-<short>` tags are deployed.
- **`values.yaml` images use `:latest`** — `values-prod.yaml` and the preview ApplicationSet override them with specific tags.
- **The refresh binary is bundled in the API image** — both `poke-api` and `refresh-db` are built in the same Dockerfile (`../../../../poke-db/api/Dockerfile`).
- **Postgres has no readiness probe** — the seed hook uses an init container to wait for connectivity.
