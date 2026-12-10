# Cluster GitOps (`cluster-gitops`)

This repository manages declarative Kubernetes manifests, platform services, and Argo CD configurations for homelab
operations and multi-application workloads including [PokeDB](https://github.com/JacobPotter/poke-db).

---

## Repository Structure

```
cluster-gitops/
├── .github/
│   └── workflows/
│       ├── promote.yml                      # Production image promotion (apps/poke-db/values-prod.yaml)
│       └── validate.yml                     # Lint and render every Helm chart on PRs
├── charts/
│   └── common/                              # Helm library chart shared by every chart below
│       └── templates/
│           ├── _helpers.tpl                 # Labels, image reference, ConfigMap
│           ├── _workload.tpl                # Deployment + Service + PVC (common.workload)
│           ├── _httproutes.tpl              # Public (HTTPS) + LAN (HTTP) HTTPRoute pair
│           └── _vault.tpl                   # VaultAuth + VaultStaticSecrets
├── apps/                                    # Application workloads (one Helm chart each)
│   ├── open-webui/                          # Open WebUI (local AI chat interface)
│   │   ├── values.yaml
│   │   └── templates/                       # Deployment/Service/PVC, HTTPRoutes
│   └── poke-db/                             # PokeDB application
│       ├── values.yaml                      # Shared defaults (images, hosts, Vault secrets)
│       ├── values-prod.yaml                 # Production image tags (managed by CI)
│       ├── values-preview.yaml              # PR preview overrides (tag/host prefix set by ApplicationSet)
│       └── templates/
│           ├── api.yaml                     # API ConfigMap, Deployment, Service
│           ├── frontend.yaml                # Frontend Deployment and Service (nginx)
│           ├── postgres.yaml                # CloudNativePG Cluster (prod: primary + replica; previews: 1)
│           ├── httproutes.yaml              # Envoy Gateway HTTPRoutes
│           ├── dispatcher-cronjob.yaml      # Scheduled PokeAPI refresh dispatcher (CronJob)
│           ├── dispatcher-seed-hook.yaml    # Argo CD PostSync hook: seeds empty databases
│           ├── worker.yaml                  # Ingestion worker Deployment
│           ├── serviceaccount.yaml          # ServiceAccount (poke-db-sa)
│           └── vault.yaml                   # VaultAuth + VaultStaticSecrets for API and Postgres
├── platform/                                # Cluster-wide platform infrastructure (Helm charts)
│   ├── argocd/                              # Argo CD configuration (Application: argocd-config)
│   │   ├── files/health/*.lua               # Custom health checks, one per <group>_<Kind>
│   │   ├── files/notifications.yaml         # Notification services, triggers, templates
│   │   └── templates/                       # argocd-cm, cmd-params, rbac, notifications, routes, Vault
│   ├── cloudnative-pg/                      # Umbrella: cloudnative-pg operator + CRDs (namespace cnpg-system)
│   ├── dns/                                 # LAN DNS: Blocky (ad blocking) + k8s_gateway for *.pttr-dev-lab
│   │   ├── values.yaml                      # Blocky config (upstreams, lists), k8s_gateway image and zone
│   │   └── templates/                       # blocky.yaml, k8s-gateway.yaml (narrow RBAC)
│   ├── envoy-gateway/                       # Umbrella: Envoy Gateway + Gateway API CRDs + `eg` GatewayClass
│   ├── gateway/                             # Shared Gateway + public HTTP-to-HTTPS redirects
│   ├── grafana/                             # Grafana with persistent storage and a LAN route
│   ├── metallb/                             # Umbrella: MetalLB + L2 pools for the Gateway and DNS LAN IPs
│   ├── local-path-postgres/                 # Second local-path provisioner: Postgres volumes on /home
│   ├── minio/                               # MinIO S3 object storage
│   ├── prometheus/                          # Prometheus with kube-state-metrics and node-exporter
│   ├── vault/                               # Umbrella: hashicorp/vault (AWS KMS auto-unseal) + LAN route
│   └── vault-secrets-operator/              # Umbrella: hashicorp/vault-secrets-operator
├── bootstrap/                               # App-of-Apps Helm chart
│   ├── root-app.yaml                        # Root Application (apply once on a fresh cluster)
│   ├── values.yaml                          # The list of Applications (path, namespace, sync wave, ...)
│   ├── files/poke-db-previews.yaml          # ApplicationSet for PR previews
│   └── templates/                           # Renders Applications, root app, ApplicationSet
├── ansible/                                 # Day-0 cluster rebuild (k3s, Argo CD, bootstrap Secrets, Vault init)
│   ├── rebuild.yml
│   └── inventory/                           # Node, versions, k3s flags; secrets.yml (git-ignored, ansible-vault)
├── terraform/
│   ├── vault-kms/                           # Long-lived AWS resources: Vault auto-unseal KMS key + IAM policy
│   ├── vault-config/                        # Vault in-cluster config: applies modules/vault
│   ├── minio-config/                        # MinIO buckets, users, policies: applies modules/minio
│   ├── modules/vault/                       # KV mount, ACL policies (policies/*.hcl), Kubernetes auth roles, baseline secrets
│   └── modules/minio/                       # Buckets + lifecycle, IAM policies, service users, credentials to Vault
├── scripts/
│   ├── apply-terraform.sh                   # Port-forward Vault/MinIO and apply terraform/vault-config, minio-config
│   └── validate-charts.sh                   # Build, lint, and render every chart
└── README.md
```

---

## Secret Management with HashiCorp Vault & Vault Secrets Operator (VSO)

All sensitive credentials across `cluster-gitops` are managed in **HashiCorp Vault Community Edition (CE)** and automatically synchronized to Kubernetes Secrets via the **Vault Secrets Operator (VSO)**.

### Architecture

```mermaid
graph TD
  subgraph Platform_Vault_Namespace [Namespace: vault]
    VaultPod[Vault CE StatefulSet / Pod]
    PVC[PersistentVolumeClaim: vault-data]
    VSO[Vault Secrets Operator Controller]
    VConn[VaultConnection: default]
    VaultPod --- PVC
  end

  subgraph Workload_Namespaces [Namespaces: poke-db / minio / argocd / monitoring]
    SA[ServiceAccount: poke-db-sa]
    VAuth[VaultAuth: poke-db-auth]
    VStaticSec[VaultStaticSecret: poke-db-api-secret]
    K8sSecret[Kubernetes Secret: api-secret]
    WorkloadPods[Pods: api, worker, CNPG Cluster postgres]
    GrafanaSA[ServiceAccount: grafana]
    GrafanaAuth[VaultAuth: grafana-auth]
    GrafanaStaticSec[VaultStaticSecret: grafana-admin]
    GrafanaSecret[Kubernetes Secret: grafana-admin]
    GrafanaPod[Deployment / Pod: grafana]
  end

  VAuth -->|References| VConn
  VAuth -->|Authenticates with| SA
  VAuth -->|Kubernetes Auth| VaultPod
  VStaticSec -->|Uses Auth| VAuth
  VStaticSec -->|Fetches KV-v2 Secret| VaultPod
  VSO -->|Reconciles & Creates| K8sSecret
  K8sSecret -->|Mounted / Consumed by| WorkloadPods
  VStaticSec -.->|rolloutRestartTargets triggers rollout| WorkloadPods
  GrafanaAuth -->|Authenticates with| GrafanaSA
  GrafanaAuth -->|Kubernetes Auth| VaultPod
  GrafanaStaticSec -->|Uses Auth| GrafanaAuth
  GrafanaStaticSec -->|Fetches KV-v2 Secret| VaultPod
  VSO -->|Reconciles & Creates| GrafanaSecret
  GrafanaSecret -->|Consumed by| GrafanaPod
  GrafanaStaticSec -.->|rolloutRestartTargets triggers rollout| GrafanaPod
```

### Key Components

1. **Vault CE Server (`platform/vault`)**:
   - Umbrella chart over the official `hashicorp/vault` Helm chart, deployed as a single-replica StatefulSet in the `vault` namespace with a 10Gi PVC mounted at `/vault/data`.
   - File storage engine with UI enabled, exposed via ClusterIP Service `vault:8200` and internal Envoy Gateway route (`vault.pttr-dev-lab`) declared in `platform/vault/values.yaml`.
   - Upstream Helm packaging maintains StatefulSet, ConfigMap, and Service lifecycle cleanly.

2. **Vault Secrets Operator (`platform/vault-secrets-operator`)**:
   - Umbrella chart over the official `hashicorp/vault-secrets-operator` Helm chart with `defaultVaultConnection` configured to the in-cluster Vault server.
   - Installs and manages VSO custom resource definitions (`VaultConnection`, `VaultAuth`, `VaultStaticSecret`, `VaultPKISecret`, `VaultDynamicSecret`).
   - Reconciles secrets continuously and updates native Kubernetes Secrets in workload namespaces.
   - Manages zero-downtime rolling updates via `rolloutRestartTargets` when secret values change in Vault.

3. **Authentication & Access Control**:
   - Workloads authenticate to Vault using Kubernetes ServiceAccounts: `poke-db-sa` in `poke-db` and `poke-db-pr-*`, `minio-sa` in `minio`, `argocd-notifications-controller` in `argocd`, `grafana` in `monitoring`, and `portfolio-sa` in `portfolio`. Each role binds only its designated ServiceAccount(s).
   - Least-privilege ACL policies restrict workloads to read only their designated KV-v2 secret paths (`secret/data/poke-db/*`, `secret/data/minio`, `secret/data/argocd/*`, `secret/data/grafana`, and `secret/data/portfolio/*`).
   - Private GHCR images: `apps/portfolio` syncs `secret/portfolio/ghcr` (`username`, and `token`, a GitHub PAT with only `read:packages`) into the `ghcr-pull` Secret of type `kubernetes.io/dockerconfigjson` through a VSO transformation template, and the `web` Deployment lists it in `imagePullSecrets`. `portfolio-sa` is used only for Vault authentication.
   - The KV-v2 mount, policies, the `auth/kubernetes` method and its roles, and the baseline secrets are declared in Terraform (`terraform/modules/vault`, applied by `terraform/vault-config`).

### Bootstrap & Initialization Runbook

`ansible/rebuild.yml` brings Vault up in two steps:

1. **Initialize** (Ansible tasks): `vault operator init` with 1 share and threshold 1 (homelab). With AWS KMS auto-unseal it
   issues **recovery keys** and Vault unseals itself; with Shamir sealing it issues unseal keys and Ansible unseals Vault.
   The root token and keys are saved to `.vault-keys.json` (git-ignored, mode 0600). Move them to a password manager.
2. **Configure** (Terraform, `scripts/apply-terraform.sh`): applies `terraform/vault-config`, waits for MinIO, then
   applies `terraform/minio-config`.

### Vault Configuration (Terraform)

`terraform/vault-config` applies `terraform/modules/vault`. It needs **Terraform 1.11 or newer**
(`brew install hashicorp/tap/terraform`) for ephemeral values and write-only attributes:

- `mounts.tf`: the KV-v2 secrets engine at `secret/`.
- `policies/*.hcl`: one HCL policy per workload (`poke-db-policy`, `minio-policy`, `argocd-policy`,
  `grafana-policy`, which can read only `secret/grafana`, and `portfolio-policy`).
- `auth_kubernetes.tf`: the `auth/kubernetes` method, its in-cluster config, and the roles `poke-db`, `minio`,
  `argocd`, `grafana`, and `portfolio`, each bound to its designated ServiceAccount(s).
- `secrets.tf`: the baseline secrets `secret/poke-db/api`, `secret/poke-db/postgres`, `secret/minio`,
  `secret/argocd/notifications`, `secret/grafana`, and `secret/portfolio/ghcr`. They are **seeded once**: Terraform writes each secret only
  when it creates it, so later applies never overwrite values changed in Vault (see the rotation runbook below).
  Values are written through write-only attributes and never stored in Terraform state, which is local and git-ignored.

Seed values can be supplied through `TF_VAR_*` variables; the Ansible bootstrap passes its configured inputs from
`secrets.yml`. Unset PokeDB, MinIO, and Grafana passwords are generated randomly; Grafana's admin user defaults to
`admin`. Unset GitHub App fields and GHCR pull credentials (`TF_VAR_ghcr_username`, `TF_VAR_ghcr_token`) are
seeded as `REPLACE_ME`, to be replaced in Vault (for example
`vault kv put secret/portfolio/ghcr username=<github-user> token=<read:packages PAT>`).

On an existing cluster, run `./scripts/apply-terraform.sh vault-config` before Grafana can start; it creates the
`grafana` Vault role and policy and seeds `secret/grafana`, which VSO needs to synchronize the `grafana-admin` Secret.

To apply by hand (port-forwards `svc/vault`, and `svc/minio` for the MinIO stack; reads the token from `VAULT_TOKEN` or
`.vault-keys.json`; shows each plan before applying):

```bash
./scripts/apply-terraform.sh                 # vault-config, then minio-config
./scripts/apply-terraform.sh vault-config    # one stack
```

The script imports Vault objects that already exist but are missing from Terraform state (the Kubernetes auth method, the
KV mount, the baseline secrets), so it adopts a Vault configured before Terraform owned it. Imported secrets keep their
values.

### Secret Management & Rotation Runbook

Workloads consume credentials synchronized from Vault by the Vault Secrets Operator. When a secret is updated in Vault, VSO detects the new KV-v2 version, updates the target Kubernetes `Secret`, and triggers rolling restarts of dependent deployments configured with `rolloutRestartTargets`.

#### 1. Methods to Access and Update Vault

You can manage secrets in Vault using any of the following methods:

- **Option A: Direct via `kubectl exec` (No local Vault CLI required)**:
  ```bash
  kubectl exec -it -n vault vault-0 -- vault kv put -mount=secret <path> <KEY>=<VALUE>
  ```
- **Option B: Local Vault CLI with Port-Forwarding**:
  ```bash
  kubectl port-forward -n vault svc/vault 8200:8200
  export VAULT_ADDR="http://127.0.0.1:8200"
  export VAULT_TOKEN="$(jq -r .root_token .vault-keys.json)" # or your Vault token
  vault kv put -mount=secret <path> <KEY>=<VALUE>
  ```
- **Option C: Vault Web UI**:
  - Access `http://vault.pttr-dev-lab` (LAN) or via port-forwarding.
  - Authenticate using the root token or user credentials.
  - Navigate to **Secrets** > **secret** > `<path>` and edit secret key-values.

---

#### 2. Updating Component Secrets

##### A. PokeDB Database Secrets (`apps/poke-db`)
PokeDB relies on two separate secrets: the Postgres superuser password and the API application database password.

```bash
# Update Postgres superuser password
kubectl exec -it -n vault vault-0 -- vault kv put -mount=secret poke-db/postgres \
  POSTGRES_PASSWORD="<new-postgres-password>"

# Update API database connection password
kubectl exec -it -n vault vault-0 -- vault kv put -mount=secret poke-db/api \
  DB_PASSWORD="<new-api-db-password>"
```
*Note: VSO also writes these values into the `postgres-superuser` and `postgres-app` basic-auth Secrets (users `postgres` and `poke`) read by the CloudNativePG `Cluster`. Both Secrets carry the `cnpg.io/reload` label, so the operator notices the change and CNPG updates the role passwords itself, with no Postgres restart. `poke-db-api-secret` declares `rolloutRestartTargets` for `Deployment/api` and `Deployment/worker`, the two Deployments that read `DB_PASSWORD` as env. VSO syncs each Secret separately, so expect brief authentication errors while the role password and the rollouts catch up. Jobs read the password when they start and need no restart.*

##### B. MinIO Object Storage Secrets (`platform/minio`)
MinIO root credentials configure admin authentication for the S3 API and web console.

```bash
kubectl exec -it -n vault vault-0 -- vault kv put -mount=secret minio \
  MINIO_ROOT_USER="minioadmin" \
  MINIO_ROOT_PASSWORD="<new-strong-password>"
```

##### C. Argo CD GitHub App Notifications Secret (`platform/argocd`)
Argo CD notifications uses GitHub App credentials to comment and post commit statuses.

```bash
# Key names must match the $-references in platform/argocd/files/notifications.yaml
kubectl exec -i -n vault vault-0 -- vault kv put -mount=secret argocd/notifications \
  github-app-id="<github-app-id>" \
  github-installation-id="<github-installation-id>" \
  github-privateKey=- < /path/to/private-key.pem
```

##### D. Grafana Admin Credentials (`platform/grafana`)
Grafana reads its admin credentials from `grafana-admin` in namespace `monitoring`, synchronized from `secret/grafana`.
Update the Vault secret with:

```bash
vault kv put -mount=secret grafana \
  admin-user="admin" \
  admin-password="<new-strong-password>"
```

Grafana uses the environment-provided admin password only when initializing a fresh database. After rotating credentials
on an existing installation, reset Grafana's stored password explicitly:

```bash
kubectl exec -n monitoring deployment/grafana -- \
  grafana cli admin reset-admin-password "<new-strong-password>"
```

---

#### 3. Verifying Secret Synchronization

After updating credentials in Vault, verify reconciliation status across namespaces:

```bash
# 1. Check sync status of all VaultStaticSecret custom resources
kubectl get vaultstaticsecrets -A

# Expected output:
# NAMESPACE   NAME                          DESTINATION SECRET            STATUS
# argocd      argocd-notifications-secret   argocd-notifications-secret   SecretSynced
# monitoring  grafana-admin                 grafana-admin                 SecretSynced
# minio       minio-secret                  minio-secret                  SecretSynced
# poke-db     poke-db-api-secret            api-secret                    SecretSynced
# poke-db     poke-db-postgres-app          postgres-app                  SecretSynced
# poke-db     poke-db-postgres-superuser    postgres-superuser            SecretSynced

# 2. Inspect detailed status or troubleshooting logs
kubectl describe vaultstaticsecret poke-db-api-secret -n poke-db

# 3. Verify destination Kubernetes Secret exists and has updated data
kubectl get secret api-secret -n poke-db -o yaml

# 4. Confirm rolling restart of target pods
kubectl rollout status deployment/api -n poke-db
```

---

#### 4. Handling Vault Pod Restarts (Unsealing)

Vault auto-unseals with AWS KMS (`platform/vault/values.yaml`), so a `vault-0` restart needs no action as long as the
`vault-kms-credentials` Secret is valid and the KMS key is enabled. If it stays sealed, check the pod logs for KMS errors:

```bash
kubectl exec -n vault vault-0 -- vault status     # Seal Type awskms, Sealed false
kubectl logs -n vault vault-0 | grep -i -E 'seal|kms'
```

Recovery keys (in your password manager) authorize recovery operations but **cannot** unseal Vault without KMS.

---

## Storage & Internal Services

### Postgres volumes (`local-path-postgres`)
Container images and default `local-path` volumes share the root filesystem, which is small. `platform/local-path-postgres`
runs a second copy of the k3s provisioner, so Postgres volumes can live on `/home` instead:

| | k3s default | `local-path-postgres` |
|---|---|---|
| StorageClass | `local-path` (default) | `local-path-postgres` (set it explicitly) |
| Provisioner name | `rancher.io/local-path` | `cluster.local/local-path-postgres` |
| Node path | `/var/lib/rancher/k3s/storage` | `/home/k3s-postgres` |
| Config | `local-path-config` in `kube-system` | `local-path-postgres-config` in `local-path-postgres` |

Both classes use `local` volumes, `WaitForFirstConsumer` binding and reclaim policy `Delete`.

- **Nothing watches `/home`.** The kubelet only evicts on its own filesystems, which here means the root disk. `/home` can
  fill with no eviction and no warning, and Postgres would then fail its writes. Check it with `df -h /home` on the node.
- **PVC sizes are not enforced.** `local-path` ignores capacity on this class too, so the limit is the free space on `/home`.
- **Images still go to the root disk.** A new Postgres image pulls onto `/`, not `/home`.
- **Keep `/home` mounted.** If it isn't mounted, the provisioner creates volumes in that path on the root disk instead.
- **Don't change `local-path-config`.** k3s rewrites it on every start, and adding a second path there would make the
  default class pick between paths at random.
- **Rebuilds** leave old volume directories behind; see [`ansible/README.md`](ansible/README.md).

### MinIO Object Storage
MinIO provides internal S3-compatible object storage for cluster workloads.

- **S3 API Endpoint**: `http://minio.minio.svc.cluster.local:9000`
- **Web Console Endpoint**: `http://minio.minio.svc.cluster.local:9001`
- **Console Access (Port-Forwarding)**:
  ```bash
  kubectl port-forward -n minio svc/minio 9001:9001
  ```
- **Credentials**: Synchronized from Vault (`secret/minio`) into `minio-secret` in namespace `minio` (`MINIO_ROOT_USER` and `MINIO_ROOT_PASSWORD`).
- **Buckets, users and policies** are managed by `terraform/minio-config` (module `terraform/modules/minio`):

  | Bucket | Lifecycle | Service user | Vault secret | Kubernetes Secret |
  |---|---|---|---|---|
  | `poke-assets` | objects under `previews/` expire after 7 days | `poke-db-worker` | `secret/poke-db/minio` | `poke-db-minio-secret` (poke-db and previews) |
  | `cluster-backups` | versioned; objects expire after 30 days, noncurrent versions after 7 | `backup-agent` | `secret/backup-agent/minio` | none yet |

  Each user can read and write only its own bucket. A Vault secret holds `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
  `S3_ENDPOINT`, `S3_BUCKET` and `S3_REGION`. Vault is the source of each user's secret: Terraform writes a random value
  there (write-only, never in state) and sets the MinIO user from it, so a recreated user always matches Vault. To rotate
  both users: `TF_VAR_credential_version=<n+1> ./scripts/apply-terraform.sh minio-config`. For `poke-db-minio-secret`,
  VSO then restarts `Deployment/api` and `Deployment/worker` through `rolloutRestartTargets`.

  **poke-db consumption** (`apps/poke-db`, helper `poke-db.s3Env`): the API and worker Deployments read
  `poke-db-minio-secret` and map `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` to the app's
  `S3_ACCESS_KEY`/`S3_SECRET_KEY`. Both mark the Secret optional (the API serves everything but `/api/v1/assets/*`
  without it). Production writes keys at the bucket root; each preview sets
  `assets.prefix: previews/pr-<N>/`, so the lifecycle rule above cleans up preview assets. To mirror assets for an
  already-seeded database without a full refresh:
  ```bash
  kubectl create job --from=cronjob/refresh-db refresh-db-assets -n poke-db --dry-run=client -o yaml \
    | yq '.spec.template.spec.containers[0].command = ["/app/refresh-db", "-assets-only"]' | kubectl apply -f -
  ```

### Monitoring (Grafana and Prometheus)
Prometheus runs internally in `monitoring`, scrapes itself, kube-state-metrics, node-exporter, and annotated pods, and
retains 15 days of metrics on an 8Gi PVC. Grafana uses a persistent 5Gi PVC and has Prometheus provisioned as its default
data source at `http://prometheus-server`.

- Grafana provisions Node Exporter Full (`1860`), Kubernetes Global, Namespaces, Nodes, and Pods (`15757`–`15760`), and
  Blocky (`13768`) dashboards from pinned Grafana.com revisions. Blocky's query-log panels stay empty because no query
  log database is configured.
- The Git-managed **PokeDB API** dashboard shows request rate, 5xx ratio, p50/p95 latency by route, and in-flight requests.
  The API exposes `http_requests_total`, `http_request_duration_seconds`, and `http_requests_in_flight` at `/metrics`,
  with route-template labels to keep metric cardinality bounded.
- The PokeDB chart annotates API pods for scraping. Until an API image containing `/metrics` is built and promoted,
  Prometheus will discover the target but receive a 404; the dashboard has data after that release rolls out.
- **Grafana LAN URL**: `http://grafana.pttr-dev-lab` (no public route).
- **Credentials**: Synchronized from Vault (`secret/grafana`) into `grafana-admin` in namespace `monitoring`.
- **Prometheus**: Cluster-internal only; there is no external HTTPRoute.

### PokeDB Postgres (CloudNativePG)
The `cloudnative-pg` operator (`platform/cloudnative-pg`) manages the PokeDB database. `apps/poke-db/templates/postgres.yaml`
renders a `Cluster` named `postgres` (PG 16, database `poke` owned by role `poke`):

- **Production**: 2 instances, a primary and a streaming replica. CNPG promotes the replica if the primary fails.
  Both run on the single k3s node, so this protects against pod failure, not node or disk loss.
- **Previews**: 1 instance (`values-preview.yaml`).
- **AppArmor**: instances run `appArmorProfile: Unconfined` (`postgres.podSecurityContext`) until the node's AppArmor problem
  is fixed. Without it, the first instance dies in startup with `FATAL could not signal for checkpoint: Permission denied`,
  and the kernel logs `apparmor="DENIED" operation="signal"`. `vault` and `frr-k8s` show the same denials, so this is
  node-wide. CNPG doesn't re-add `runAsNonRoot` or `fsGroup` when this field is set, so the values set them explicitly,
  along with `runAsUser` and `runAsGroup`. Seccomp stays `RuntimeDefault`.
- **Primary restarts**: deleting or restarting the primary can refuse new connections for about 3 minutes. CNPG's smart
  shutdown waits up to `smartShutdownTimeout` (180s by default) while app pools hold sessions open, and in the pre-merge
  test promotion came 3m18s after the request. For planned work, switch over first with `kubectl cnpg promote postgres
  <replica-instance>` (needs the `cnpg` plugin), where the old primary goes straight to a fast shutdown.
- **Footprint**: `50m` CPU and `256Mi` memory requested per instance, `512Mi` memory limit, `shared_buffers: 32MB`,
  `max_connections: 100` (`postgres.resources` and `postgres.parameters` in values). Production totals `512Mi` requested
  and `1Gi` limit; each preview adds `256Mi` and `512Mi`.
- **Storage**: `2Gi` per instance in StorageClass `local-path-postgres`, under `/home/k3s-postgres`
  ([Postgres volumes](#postgres-volumes-local-path-postgres)). The class does not enforce PVC capacity and the kubelet
  does not watch `/home`, so the real limit is free space there, and nothing warns as it fills. WAL can reach PostgreSQL's default `max_wal_size` (1GB, a soft limit). `max_slot_wal_keep_size: 1GB` stops a stuck
  replication slot from retaining more than that; past the cap the replica loses its slot and needs re-cloning.
  Production sets `wal_keep_size: 128MB` and previews `0`, since they have no replica.
- **Services**: `postgres-rw` (primary; used by the API, the workers and the `dispatcher-seed` hook), `postgres-ro`
  (replicas only), `postgres-r` (any instance). The `dispatcher` CronJob sees `DB_HOST` through `api-config` but gets no
  `DB_PASSWORD`; only the seed hook does.
- **Cutover from the old Deployment**: the new database starts empty and the PostSync seed hook reseeds it from PokeAPI.
  Follow the [cutover runbook](#pokedb-postgres-cutover-runbook); merging without it can delete the old database.

```bash
kubectl get cluster -n poke-db                 # instances ready, current primary
kubectl get pods -n poke-db -L cnpg.io/instanceRole   # one primary, one replica
kubectl logs -n cnpg-system deploy/cloudnative-pg
```

### PokeDB Postgres cutover runbook

Use this once, to move production from the old Postgres Deployment to the CNPG `Cluster`. Remove it in stage 5.

**What the repo does and does not protect.** There is no health gate in front of an automated prune. `poke-db-prod`
normally auto-syncs with prune. #111 installed the operator and set `autoSync: false` on it, but `root-bootstrap` has no
sync policy in Git, so those only take effect once `root-bootstrap` has been synced. If `poke-db-prod` were still automated
when the chart change reaches `main`, Argo CD would delete the old Deployment and `postgres-pvc` with no backup.

Stage 1 and the storage prerequisite are done, and the pre-merge tests have passed. **Don't merge the chart change outside a
planned window:** merging starts stage 2, and any prod sync after that is the cutover. Nothing in the repo
enforces this.

Previews are not protected at all. They track `main` and auto-sync with prune, so merging the chart change replaces every
open preview's database at once.

**Before merging: confirm stage 1 and the storage prerequisite are still live, and run the disk check.**

**Stage 1: install the operator and make `poke-db-prod` manual.** Done through #111. Confirm it is live:

```bash
argocd app get poke-db-prod -o json | jq '.spec.syncPolicy.automated'    # must print null
kubectl get crd clusters.postgresql.cnpg.io
kubectl rollout status -n cnpg-system deploy/cloudnative-pg
```

**Storage prerequisite.** Done through #112. The `Cluster` asks for StorageClass `local-path-postgres`, and its PVCs stay
Pending without it. Confirm it is live:

```bash
kubectl get storageclass local-path-postgres
kubectl rollout status -n local-path-postgres deploy/local-path-postgres
```

**Disk check.** Run this on the node before the tests and again before stage 3:

```bash
df -h / /home
```

Continue only with about 5 GiB free on `/` and 10 GiB free on `/home`. The data goes to `/home`, but the Postgres image
still pulls onto `/`, where the kubelet starts evicting pods at 5% free. The test's image pull used about 0.7 GiB of `/`.
The 10 GiB is a safety margin, not a measured need: the full seed produced 123 MB of `pgdata` on the primary.

**Pre-merge tests.** These passed on the real node at `1725132`; the results are in #110. Rerun them if the chart changes.
They apply the branch directly with `kubectl`, since real previews track `main`, in a throwaway namespace inside the Vault
role's `poke-db-pr-*` pattern. The `postgres` settings give it production's shape: 2 instances, a replication slot and
`wal_keep_size: 128MB`.

```bash
NS=poke-db-pr-9999
helm dependency build apps/poke-db
helm template $NS apps/poke-db -n $NS -f apps/poke-db/values-preview.yaml \
  --set api.image.tag=<tag from values-prod.yaml> --set frontend.image.tag=<tag> \
  --set postgres.instances=2 --set postgres.parameters.wal_keep_size=128MB \
  --set routes.hostPrefix=pr-9999. --set assets.prefix=previews/pr-9999/ --set dispatcher.suspend=true > manifest.yaml
# Remove the VaultStaticSecret poke-db-minio-secret from manifest.yaml. Without it, workers log
# "asset storage disabled" and nothing writes to MinIO on the root disk.
kubectl apply -n $NS -f manifest.yaml
```

Without Argo CD, the seed Job starts straight away, its init container waits for the `Cluster`, and the Job and its logs
survive success. Follow it with `kubectl get job -n $NS dispatcher-seed -w`.

1. **Full seed sizing.** While the seed runs, sample memory, connections and the slot. When it ends, check restarts, disk
   and the logs. Run `du` once per path: given both, it prints only `pgdata`, because `pg_wal` is nested inside it.
   ```bash
   NS=poke-db-pr-9999
   INSTANCES="-l cnpg.io/cluster=postgres,cnpg.io/podRole=instance"
   PRIMARY=$(kubectl get pods -n $NS -l cnpg.io/instanceRole=primary -o jsonpath='{.items[0].metadata.name}')

   # During the seed
   kubectl top pod -n $NS $INSTANCES --containers
   kubectl exec -n $NS $PRIMARY -c postgres -- psql -c \
     "SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend'"
   kubectl exec -n $NS $PRIMARY -c postgres -- psql -c \
     "SELECT slot_name, active, wal_status FROM pg_replication_slots"

   # After the seed
   kubectl get pods -n $NS $INSTANCES -L cnpg.io/instanceRole    # the RESTARTS column
   for pod in postgres-1 postgres-2; do
     kubectl exec -n $NS $pod -c postgres -- du -sh /var/lib/postgresql/data/pgdata
     kubectl exec -n $NS $pod -c postgres -- du -sh /var/lib/postgresql/data/pgdata/pg_wal
   done
   kubectl logs -n $NS job/dispatcher-seed --all-containers | grep -iE 'permission denied|must be owner'
   kubectl logs -n $NS -l app=worker --all-containers --prefix --tail=-1 --max-log-requests=6 \
     | grep -iE 'permission denied|must be owner'
   kubectl logs -n $NS $PRIMARY -c postgres | grep -iE 'permission denied|must be owner'
   ```
   Pass:
   - neither instance restarts, and each stays under about 400Mi;
   - connections stay well under 100;
   - `pgdata` (which includes `pg_wal`) stays well under 2Gi on both instances;
   - the slot `_cnpg_...` is `active` with `wal_status` `reserved` or `extended`, never `unreserved` or `lost`;
   - no permission errors, since the app now connects as `poke` and not as the superuser.

   Otherwise raise `postgres.resources.limits.memory` or `postgres.storageSize` and repeat.
2. **Clean stop and failover.** The old Deployment carried unconfined AppArmor and seccomp profiles, extra capabilities, a
   signal trap and a stale-PID cleanup. The CNPG `Cluster` keeps only the unconfined AppArmor profile, because Postgres
   fails at startup without it on this node, so this tests whether the rest were still needed. Run this after the seed.
   CNPG advises switching over rather than deleting a primary, because of the risk of data loss, so do this only on the
   throwaway namespace.
   ```bash
   kubectl get pods -n $NS -L cnpg.io/instanceRole
   PRIMARY=$(kubectl get pods -n $NS -l cnpg.io/instanceRole=primary -o jsonpath='{.items[0].metadata.name}')

   # Second terminal
   kubectl logs -n $NS $PRIMARY -c postgres -f > deleted-primary.log

   # First terminal
   time kubectl delete pod -n $NS $PRIMARY

   # Once the replacement pod is Running
   grep -E 'received (smart|fast|immediate) shutdown request|database system is shut down' deleted-primary.log
   kubectl get pods -n $NS -L cnpg.io/instanceRole
   kubectl get cluster -n $NS
   kubectl logs -n $NS $PRIMARY -c postgres | grep 'not properly shut down'    # the replacement, must print nothing
   NEW_PRIMARY=$(kubectl get pods -n $NS -l cnpg.io/instanceRole=primary -o jsonpath='{.items[0].metadata.name}')
   kubectl exec -n $NS $NEW_PRIMARY -c postgres -- psql -c \
     "SELECT slot_name, active, wal_status FROM pg_replication_slots"
   ```
   Pass:
   - `deleted-primary.log` shows a smart or fast shutdown request followed by `database system is shut down`, with no
     immediate shutdown;
   - the other instance is promoted to primary;
   - the deleted instance returns under the same name as a replica, the `Cluster` returns to `Cluster in healthy state`,
     and the new primary's slot is `active`.

   Expect the delete to take about 3.5 minutes while the apps hold sessions open: the test took 212s, because the smart
   shutdown waited out its full 180s (`smartShutdownTimeout`) before the fast shutdown. A delete that hangs towards CNPG's 1800s `stopDelay`, or an immediate shutdown, is a
   failure: **do not merge**.
3. Clean up: `kubectl delete ns $NS`. In the test, this also removed the PVs.

The tests don't cover asset mirroring to MinIO (it is off), Argo CD's health gate and PostSync hook (stage 3 is the first
time those run), a replica's clean stop, or WAL behavior under a stalled replica.

**Stage 2: merge this PR.** `poke-db-prod` goes OutOfSync and nothing changes in production.

> **From this merge until stage 3 starts, do not sync `poke-db-prod`.** Any sync is the cutover, with no dump taken. That
> includes `argocd app sync`, the Sync button in the UI, and a sync meant only to ship an image promotion. Promotions still
> commit to `values-prod.yaml`, but none deploy until stage 3. Keep the gap between stage 2 and stage 3 short.
>
> The UI's **Prune** checkbox has the same effect as `--prune`: it deletes the old Deployment and `postgres-pvc`. Leave it
> unchecked until the rollback step that calls for it.

- Every open preview rebuilds and reseeds at the same time, on one node. List them with
  `argocd app list | grep poke-db-pr-`. To limit the load, remove their labels first
  (`gh pr edit <N> --repo JacobPotter/poke-db --remove-label preview`, which deletes that preview) and re-add them one at
  a time afterwards.
- A preview whose sync fails will not auto-retry on the same commit. Run `argocd app sync poke-db-pr-<N>`.

**Stage 3: cut over production.** Allow up to 2 hours (the seed hook's deadline), and keep it clear of the nightly
dispatcher at 00:00 UTC. Repeat the disk check, then back up the old database to `/mnt/media` on the node. It's a plain
file, so NTFS is fine there, and the root disk has no room for it. Run this on the node as root, because the k3s kubeconfig
is mode `0600`:

```bash
sudo -i
mountpoint /mnt/media && df -h /mnt/media    # if it isn't mounted, the dump would land on the root disk
DUMP=/mnt/media/poke-db-pre-cnpg-$(date +%Y%m%d%H%M).dump
k3s kubectl exec -n poke-db deploy/postgres -- sh -c \
  'PGPASSWORD="$POSTGRES_PASSWORD" pg_dump -h 127.0.0.1 -U postgres -d postgres -Fc' > "$DUMP"
k3s kubectl exec -i -n poke-db deploy/postgres -- pg_restore --list < "$DUMP" | head    # must list the tables
```

Under Argo CD, `dispatcher-seed` is deleted as soon as it succeeds, and its logs with it. To keep them, and the logs of the
workers doing the writes as role `poke`, start this in a second terminal before the sync. The Job appears once the
`Cluster` and Deployments are healthy.

```bash
NS=poke-db
until kubectl get job -n $NS dispatcher-seed >/dev/null 2>&1; do sleep 5; done
kubectl logs -n $NS -f job/dispatcher-seed --all-containers > seed.log &
kubectl logs -n $NS -f -l app=worker --all-containers --prefix --max-log-requests=6 > worker.log
```

Then sync, **without `--prune`** (or with the UI's Prune checkbox unchecked), so the old Deployment and `postgres-pvc` stay
in place:

```bash
argocd app sync poke-db-prod
```

If the seed's first attempt fails, let it retry. In the pre-merge test it exited with `job completed with 12 failed tasks`
about 5 seconds after dispatch and succeeded on the container restart. The cause is unproven; workers being rolled by VSO's
first secret sync is the likely one.

The API and workers roll onto `postgres-rw` once the `Cluster` is ready. Argo CD's built-in `Cluster` health check holds the
PostSync seed until the `Cluster` is healthy. The API serves an empty database until the seed fills it, which is the
downtime. The app stays OutOfSync afterwards because the old resources still need pruning; that is expected.

**Stage 4: verify.**

```bash
kubectl get cluster -n poke-db                                  # Cluster in healthy state, 2 ready
kubectl get pods -n poke-db -L cnpg.io/instanceRole             # one primary, one replica
PRIMARY=$(kubectl get pods -n poke-db -l cnpg.io/instanceRole=primary -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n poke-db $PRIMARY -c postgres -- psql -c \
  "SELECT slot_name, active, wal_status FROM pg_replication_slots"
# Approximate row counts, new database then old. They should broadly match. Use the primary:
# replicas don't count replayed rows in these statistics, so a replica would show them near zero.
Q="SELECT relname, n_live_tup FROM pg_stat_user_tables ORDER BY relname"
kubectl exec -n poke-db $PRIMARY -c postgres -- psql -d poke -c "$Q"
kubectl exec -n poke-db deploy/postgres -- sh -c \
  "PGPASSWORD=\"\$POSTGRES_PASSWORD\" psql -h 127.0.0.1 -U postgres -d postgres -c \"$Q\""
```

Then load `https://poke-db.webwizardssoftware.com` and let one nightly dispatcher run pass.

**Stage 5: finish.** This deletes the old database, so treat it as the point of no easy return. In one PR, remove
`autoSync: false` from `poke-db-prod` and delete this runbook. After merging, run
`argocd app sync root-bootstrap --resource argoproj.io:Application:poke-db-prod`.
`poke-db-prod` is automated again and prunes the old Deployment, Service, ConfigMap, VaultStaticSecret and `postgres-pvc`,
which is what frees its space on the root disk. Check with `kubectl get pvc -n poke-db`.

**Rollback before stage 5.** The old database is untouched, and whatever was written to the new one is lost. Revert the
merge of this PR in a new PR. `bootstrap/values.yaml` came in through #111 and #112, so the revert keeps the operator, the
`local-path-postgres` provisioner and `autoSync: false`. Previews revert with it, go back to the root disk and reseed, so
check `df -h /` first.

```bash
git revert -m 1 <merge-sha-of-this-PR>
# After the revert reaches main:
argocd app sync poke-db-prod --prune    # prunes the Cluster and leaves the old Postgres alone
```

**Rollback after stage 5.** The old volume is gone, so the dump in `/mnt/media` is the only copy. Revert this PR the same
way; Argo CD recreates the old Deployment on a new, empty volume on the root disk and seeds it. When the seed has finished,
restore over it, on the node as root:

```bash
k3s kubectl exec -i -n poke-db deploy/postgres -- sh -c \
  'PGPASSWORD="$POSTGRES_PASSWORD" pg_restore -h 127.0.0.1 -U postgres -d postgres --clean --if-exists' \
  < /mnt/media/poke-db-pre-cnpg-<timestamp>.dump
```

### Open WebUI (Local AI Interface)
Open WebUI provides a ChatGPT-compatible web interface connected to the host Ollama runtime.

- **Internal Service Endpoint**: `http://open-webui.open-webui.svc.cluster.local:8080`
- **Host Ollama Integration**: Connected to Ollama via downward API (`status.hostIP:11434`).
- **Persistent Storage**: Backed by a 10Gi RWO volume for sqlite metadata, chats, and user settings.
- **Routing**: Strictly internal LAN access via `http://open-webui.pttr-dev-lab`, `http://chat.pttr-dev-lab`, or `http://ai.pttr-dev-lab` (no external exposure).

---

## LAN DNS (Blocky)

`platform/dns` (Application `dns`) provides ad-blocking DNS for the whole LAN. It is stateless: there is no PVC, and all
configuration lives in `platform/dns/values.yaml`.

```mermaid
graph LR
  DHCP[Router DHCP] -->|DNS 1| Blocky
  DHCP -->|DNS 2| RouterDNS[Router DNS]
  Client[LAN client] -->|53 on 192.168.0.214| Blocky
  Blocky -->|pttr-dev-lab| K8sGW[k8s_gateway]
  K8sGW -->|reads| Routes[HTTPRoutes + Gateway]
  Blocky -->|other names, DNS-over-TLS| Upstream[Cloudflare / Quad9]
  RouterDNS --> Upstream
  Client -->|80/443 on 192.168.0.213| Envoy[Envoy Gateway]
```

- **Blocky** listens on UDP and TCP 53 at `192.168.0.214`, the only address in the MetalLB `dns` pool
  (`platform/metallb/values.yaml`). That pool has `autoAssign: false`, so Envoy Gateway can never take it, and the
  Service requests it with `metallb.io/address-pool: dns`. `externalTrafficPolicy: Local` keeps client IPs in Blocky's
  logs. The address is LAN-only: there is no router port-forward.
- **Filtering**: names on the `ads` denylists resolve to `0.0.0.0`; allowlist entries override them. Everything else goes
  to the DNS-over-TLS upstreams, never to CoreDNS or the router. Blocky serves queries while the lists download.
- **`*.pttr-dev-lab`**: Blocky forwards the zone to `k8s-gateway` (ClusterIP), which answers with the Gateway address
  (`192.168.0.213`) for any HTTPRoute hostname, including PR previews, and NXDOMAIN for unknown names. It answers A
  records only. `*.webwizardssoftware.com` still resolves through public DNS.
- **k8s_gateway** (`ghcr.io/k8s-gateway/k8s_gateway`) is templated locally rather than through the upstream chart, so
  its ClusterRole is limited to `get` on the `gatewayclasses`/`httproutes` CRDs and `list`/`watch` on Gateways and
  HTTPRoutes. When bumping its image, recheck which resources the new version reads (see the comment in
  `platform/dns/templates/k8s-gateway.yaml`).
- **Metrics**: Prometheus scrapes Blocky (`:4000/metrics`) and k8s_gateway (`:9153/metrics`); Grafana has a Blocky dashboard.

### Changing Blocklists and Upstreams

Edit `blocky.config` in `platform/dns/values.yaml` (`blocking.denylists`, `blocking.allowlists`,
`upstreams.groups.default`) and open a PR. After merge, Argo CD rolls Blocky; the `checksum/config` annotation changes,
and `maxUnavailable: 0` keeps the old pod serving until the new one is Ready.

Blocky's HTTP API is not exposed. To pause blocking or refresh lists temporarily:

```bash
kubectl -n dns port-forward deploy/blocky 4000
curl http://localhost:4000/api/blocking/status
curl "http://localhost:4000/api/blocking/disable?duration=5m"
curl -X POST http://localhost:4000/api/lists/refresh
```

The Grafana dashboard's blocking-control links target `http://localhost:4000` and work while this port-forward runs.

### Router Cutover Runbook

1. **Reserve the DNS IP.** Make sure `192.168.0.214` is outside the router's DHCP range, or reserve it. If you use a
   different address, change the `dns` pool in `platform/metallb/values.yaml` first. An address conflict breaks DNS.
2. **Merge and wait** for the `metallb` and `dns` Applications to be Synced and Healthy, and for
   `kubectl -n dns get svc blocky` to show `EXTERNAL-IP 192.168.0.214`.
3. **Test from one client** before touching DHCP:
   ```bash
   dig @192.168.0.214 ad.doubleclick.net +short             # 0.0.0.0 (blocked)
   dig @192.168.0.214 example.com +short                    # public address (allowed)
   dig @192.168.0.214 grafana.pttr-dev-lab +short           # 192.168.0.213
   dig @192.168.0.214 pr-<N>.poke-db.pttr-dev-lab +short    # 192.168.0.213 (open preview)
   dig @192.168.0.214 nope.pttr-dev-lab                     # NXDOMAIN
   dig @192.168.0.214 argocd.webwizardssoftware.com +short  # public DNS answer
   dig @192.168.0.214 example.com +tcp +short               # TCP works
   ```
4. **Router upstream.** Confirm the router's own DNS forwards to independent upstreams (ISP or public resolvers), never
   to `192.168.0.214`, or the fallback loops back into the cluster.
5. **DHCP.** Hand out `192.168.0.214` as the first DNS server and the router as the second. Check IPv6 too: if the router
   advertises its own IPv6 DNS server (RA/RDNSS or DHCPv6), clients can bypass Blocky over IPv6. Then renew client leases.
6. **Keep the node independent.** Do not point the k3s node's resolver (`/etc/resolv.conf`, systemd-resolved) at
   Blocky. The node must keep resolving through the router or a public resolver, so image pulls during a rebuild work
   and CoreDNS never depends on Blocky.

**Rollback:** set the router as the only DHCP DNS server again and renew client leases. To stop the workload too, set
`autoSync: false` on the `dns` entry in `bootstrap/values.yaml` or remove the entry.

**Trade-offs:**

- The router fallback is unfiltered. Operating systems choose between DNS servers differently, so some queries skip
  Blocky even while it is healthy. That fallback also keeps the LAN resolving names while k3s is down or being rebuilt.
- `*.pttr-dev-lab` resolves through the fallback only if the router serves that zone itself.

---

## Traffic & Ingress Routing Flow

- **Public HTTPS Traffic (`*.webwizardssoftware.com`)**: Terminated on Envoy Gateway port 443 with TLS wildcard
  certificates and routed directly to backend services (`frontend:80`, `argocd-server:80`).
- **Public HTTP Redirection**: Port 80 requests for `*.webwizardssoftware.com` are upgraded via Gateway API
  `RequestRedirect` filter to `https://` with HTTP 301.
- **Internal LAN Traffic (`*.pttr-dev-lab`)**: Routes directly on port 80 over HTTP without forced redirection.
  Names resolve through Blocky and k8s_gateway (see [LAN DNS](#lan-dns-blocky)).

---

## Release & Promotion Flow

1. **Production Deployment (`promote.yml`)**:
   - When application code is merged to `main` in `JacobPotter/poke-db`, CI sends a `repository_dispatch` event
     (`promote-prod`) to this repository.
   - The `.github/workflows/promote.yml` workflow updates `api.image.tag` and `frontend.image.tag` in
     `apps/poke-db/values-prod.yaml` (with `yq`) and commits the change to `main`.
   - Argo CD synchronizes `apps/poke-db` with `values-prod.yaml` and rolls out the updated containers into the `poke-db`
     namespace.

2. **Pull Request Preview Environments**:
   - The Argo CD ApplicationSet (`bootstrap/files/poke-db-previews.yaml`) monitors PRs in `JacobPotter/poke-db` labeled
     `preview`.
   - For each matching PR, an ephemeral environment `poke-db-pr-<N>` is created from the `apps/poke-db` chart with
     `values-preview.yaml`, passing `pr-<N>` image tags and a `pr-<N>.` host prefix as values, and exposing
     traffic under `http://pr-<N>.poke-db.pttr-dev-lab` and `http://pr-<N>.poke-db.webwizardssoftware.com`.
   - Previews are served over plain HTTP. The gateway certificate covers only `*.webwizardssoftware.com` (one label),
     so `pr-<N>.poke-db.webwizardssoftware.com` has no valid certificate; HTTPS loads only after a certificate warning.
   - Removing the `preview` label or closing the PR automatically destroys the preview environment.

---

## App-of-Apps & Cluster Bootstrap Flow

The repository adopts the **App-of-Apps pattern** via `bootstrap/` to manage, register, and synchronize all applications declaratively.

### 1. Unified Bootstrap Deployment

`bootstrap/` is a Helm chart: every entry in `bootstrap/values.yaml` becomes an Argo CD Application pointing at a chart in
this repo. Apply the root Application once; it then manages itself and everything else:

```bash
kubectl apply -f bootstrap/root-app.yaml
```

| Application | Chart | Namespace | Sync wave |
|---|---|---|---|
| `metallb` | `platform/metallb` | `metallb-system` | -4 |
| `envoy-gateway` (server-side apply) | `platform/envoy-gateway` | `envoy-gateway-system` | -3 |
| `vault-secrets-operator` | `platform/vault-secrets-operator` | `vault` | -2 |
| `cloudnative-pg` (server-side apply) | `platform/cloudnative-pg` | `cnpg-system` | -2 |
| `vault` (manual sync) | `platform/vault` | `vault` | -1 |
| `gateway` | `platform/gateway` | `default` | 0 |
| `dns` | `platform/dns` | `dns` | 0 |
| `argocd-config` | `platform/argocd` | `argocd` | 0 |
| `local-path-postgres` | `platform/local-path-postgres` | `local-path-postgres` | 0 |
| `minio` | `platform/minio` | `minio` | 0 |
| `prometheus` | `platform/prometheus` | `monitoring` | 0 |
| `grafana` | `platform/grafana` | `monitoring` | 0 |
| `poke-db-prod` | `apps/poke-db` + `values-prod.yaml` | `poke-db` | 1 |
| `open-webui` | `apps/open-webui` | `open-webui` | 1 |
| `portfolio-prod` | `apps/portfolio` + `values-prod.yaml` | `portfolio` | 1 |
| `poke-db-previews` (ApplicationSet) | `apps/poke-db` + `values-preview.yaml` | `poke-db-pr-<N>` | 1 |

Sync waves order creation only. Applications whose resources need CRDs from another Application (VSO, Gateway API)
use `SkipDryRunOnMissingResource=true` plus a retry backoff, so they converge once the CRDs exist.

To add a component: create a chart (depend on `charts/common` via `file://../../charts/common`), then add an entry to
`bootstrap/values.yaml`.

### Fresh Cluster Rebuild Runbook

Long-lived AWS resources stay in Terraform; the disposable cluster is rebuilt by Ansible (details in
[`ansible/README.md`](ansible/README.md)):

1. One time: `terraform -chdir=terraform/vault-kms apply` (KMS key, alias, IAM policy).
2. Create the encrypted secrets file: `ansible/inventory/group_vars/all/secrets.yml` from `secrets.example.yml`
   (KMS access key, TLS cert/key, optional seed values), then `ansible-vault encrypt` it.
3. `cd ansible && ansible-playbook rebuild.yml -K --ask-vault-pass`. It wipes and reinstalls k3s, installs Argo CD,
   creates the bootstrap Secrets, syncs `root-bootstrap` and `vault`, initializes Vault, and applies
   `terraform/vault-config` (KV mount, policies, Kubernetes auth, baseline secrets) and `terraform/minio-config` (buckets,
   service users) with `scripts/apply-terraform.sh`.
4. Move the root token and recovery key from `.vault-keys.json` to a password manager.
5. Confirm `kubectl get vaultstaticsecrets -A` shows every secret synced and all Applications are Synced/Healthy.

### 2. Custom ArgoCD Health Checks for Vault Secrets Operator

To ensure ArgoCD accurately evaluates the health of custom resources without false-positive progressing or degraded states, custom Lua scripts are configured in `platform/argocd/files/health/` (rendered into `argocd-cm`) aligned with the VSO OpenAPI status schemas:
- `secrets.hashicorp.com/VaultConnection`: Evaluates `status.valid == true` as `Healthy` and `status.valid == false` or `status.error` as `Degraded`.
- `secrets.hashicorp.com/VaultAuth`: Evaluates `status.valid == true` as `Healthy` and `status.valid == false` or `status.error` as `Degraded`.
- `secrets.hashicorp.com/VaultStaticSecret`: Evaluates presence of `status.secretMAC` as `Healthy` and `status.error` as `Degraded`.
- `secrets.hashicorp.com/VaultDynamicSecret`: Evaluates presence of `status.secretMAC` as `Healthy` and `status.error` as `Degraded`.
- `secrets.hashicorp.com/VaultPKISecret`: Evaluates presence of `status.secretMAC` as `Healthy` and `status.error` as `Degraded`.

---

## Local Validation

Build dependencies, lint, and render every chart (with each `values-<env>.yaml`):

```bash
scripts/validate-charts.sh rendered/     # rendered manifests are written to rendered/
```

Render a single chart/environment:

```bash
helm dependency build apps/poke-db
helm template poke-db-prod apps/poke-db -n poke-db -f apps/poke-db/values-prod.yaml

# Simulate a PR preview
helm template poke-db-pr-42 apps/poke-db -n poke-db-pr-42 -f apps/poke-db/values-preview.yaml \
  --set api.image.tag=pr-42,frontend.image.tag=pr-42,routes.hostPrefix=pr-42.
```
