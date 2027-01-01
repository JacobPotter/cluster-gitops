# Cluster GitOps (`cluster-gitops`)

[![Validate](https://github.com/JacobPotter/cluster-gitops/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/JacobPotter/cluster-gitops/actions/workflows/validate.yml?query=branch%3Amain)
[![Argo CD: poke-db-prod](https://argo.webwizardssoftware.com/api/badge?name=poke-db-prod&showAppName=true)](https://argo.webwizardssoftware.com/applications/argocd/poke-db-prod)
[![Argo CD: wwsd-site-prod](https://argo.webwizardssoftware.com/api/badge?name=wwsd-site-prod&showAppName=true)](https://argo.webwizardssoftware.com/applications/argocd/wwsd-site-prod)
[![Argo CD: portfolio-prod](https://argo.webwizardssoftware.com/api/badge?name=portfolio-prod&showAppName=true)](https://argo.webwizardssoftware.com/applications/argocd/portfolio-prod)
[![Argo CD: herbal-natural-prod](https://argo.webwizardssoftware.com/api/badge?name=herbal-natural-prod&showAppName=true)](https://argo.webwizardssoftware.com/applications/argocd/herbal-natural-prod)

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
│   ├── wwsd-site/                           # Web Wizards site (www.webwizardssoftware.com)
│   │   ├── values.yaml                      # Shared defaults (images, SMTP settings, hosts, Vault secrets)
│   │   ├── values-prod.yaml                 # Production image tags (managed by CI)
│   │   ├── values-preview.yaml              # PR preview overrides (tag/host prefix set by ApplicationSet)
│   │   └── templates/                       # web (nginx), contact (form email), HTTPRoutes, Vault
│   ├── herbal-natural/                      # Herbal Natural storefront (Next.js) and Medusa backend
│   │   ├── values.yaml                      # Shared defaults (image, LAN host, Vault secrets)
│   │   ├── values-prod.yaml                 # Production image tag
│   │   ├── values-preview.yaml              # PR preview overrides (tags/hosts set by ApplicationSet)
│   │   └── templates/                       # web, HTTPRoute, Vault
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
│   ├── tailscale/                           # VPN: Tailscale subnet router for the LAN
│   ├── dns/                                 # LAN DNS: Blocky (ad blocking) + k8s_gateway for *.webwizards-lab
│   │   ├── values.yaml                      # Blocky config (upstreams, lists), k8s_gateway image and zone
│   │   └── templates/                       # blocky.yaml, k8s-gateway.yaml (narrow RBAC)
│   ├── envoy-gateway/                       # Umbrella: Envoy Gateway + Gateway API CRDs + `eg` GatewayClass
│   ├── gateway/                             # Shared Gateway + public HTTP-to-HTTPS redirects
│   ├── alloy/                               # Alloy: node log agent + OTLP/Faro gateway (rum.* routes)
│   ├── grafana/                             # Grafana with persistent storage and a LAN route
│   ├── k6-operator/                         # Umbrella: grafana/k6-operator + TestRun CRDs (namespace k6-operator)
│   ├── crossplane/                          # Umbrella: Crossplane + provider-opentofu, runs OpenTofu modules (docs/crossplane.md)
│   ├── metallb/                             # Umbrella: MetalLB + L2 pools for the Gateway and DNS LAN IPs
│   ├── local-path-postgres/                 # Second local-path provisioner: Postgres volumes on /home
│   ├── maintenance/                         # 503 page for offline production hosts (wwsd-site, portfolio)
│   ├── minio/                               # MinIO S3 object storage
│   ├── loki/                                # Loki (logs), monolithic with filesystem storage
│   ├── prometheus/                          # Prometheus with kube-state-metrics and node-exporter
│   ├── tempo/                               # Tempo (traces), single binary with local storage
│   ├── vault/                               # Umbrella: hashicorp/vault (AWS KMS auto-unseal) + LAN route
│   ├── vault-secrets-operator/              # Umbrella: hashicorp/vault-secrets-operator
│   └── workload-defaults/                   # MutatingAdmissionPolicy: cap revision history at 3 cluster-wide
├── bootstrap/                               # App-of-Apps Helm chart
│   ├── root-app.yaml                        # Root Application (apply once on a fresh cluster)
│   ├── values.yaml                          # The list of Applications (path, namespace, sync wave, ...)
│   ├── files/poke-db-previews.yaml          # ApplicationSet for poke-db PR previews
│   ├── files/portfolio-previews.yaml        # ApplicationSet for portfolio PR previews
│   ├── files/wwsd-site-previews.yaml        # ApplicationSet for Web Wizards site PR previews
│   ├── files/herbal-natural-previews.yaml   # ApplicationSet for Herbal Natural PR previews
│   └── templates/                           # Renders Applications, root app, ApplicationSets
├── ansible/                                 # k3s nodes: join agents (join-agent.yml), full rebuild + day-0 bootstrap (rebuild.yml)
│   ├── rebuild.yml
│   └── inventory/                           # Node, versions, k3s flags; secrets.yml (git-ignored, ansible-vault)
├── terraform/
│   ├── vault-kms/                           # Long-lived AWS resources: Vault auto-unseal KMS key + IAM policy
│   ├── vault-config/                        # Vault in-cluster config: applies modules/vault
│   ├── minio-config/                        # MinIO buckets, users, policies: applies modules/minio
│   ├── modules/stripe-webhook/              # Stripe webhook endpoint per preview, run by Crossplane (docs/crossplane.md)
│   ├── modules/vault/                       # KV mount, ACL policies (policies/*.hcl), Kubernetes auth roles, baseline secrets
│   └── modules/minio/                       # Buckets + lifecycle, IAM policies, service users, credentials to Vault
├── scripts/
│   ├── apply-terraform.sh                   # Port-forward Vault/MinIO and apply terraform/vault-config, minio-config
│   ├── validate-charts.sh                   # Build, lint, and render every chart
│   ├── ansible-vault-pass                   # Ansible vault password from 1Password (op), opt-in
│   └── verify-lan-dns.sh                    # Read-only LAN DNS checks (Blocky, LAN zone, node records)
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
   - File storage engine with UI enabled, exposed via ClusterIP Service `vault:8200` and a LAN-only HTTPS route (`vault.webwizardssoftware.com`) declared in `platform/vault/values.yaml`.
   - Upstream Helm packaging maintains StatefulSet, ConfigMap, and Service lifecycle cleanly.

2. **Vault Secrets Operator (`platform/vault-secrets-operator`)**:
   - Umbrella chart over the official `hashicorp/vault-secrets-operator` Helm chart with `defaultVaultConnection` configured to the in-cluster Vault server.
   - Installs and manages VSO custom resource definitions (`VaultConnection`, `VaultAuth`, `VaultStaticSecret`, `VaultPKISecret`, `VaultDynamicSecret`).
   - Reconciles secrets continuously and updates native Kubernetes Secrets in workload namespaces.
   - Manages zero-downtime rolling updates via `rolloutRestartTargets` when secret values change in Vault.

3. **Authentication & Access Control**:
   - Workloads authenticate to Vault using Kubernetes ServiceAccounts: `poke-db-sa` in `poke-db` and `poke-db-pr-*`, `minio-sa` in `minio`, `argocd-notifications-controller` in `argocd`, `grafana` in `monitoring`, `portfolio-sa` in `portfolio`, `wwsd-site-sa` in `wwsd-site`, `herbal-natural-sa` in `herbal-natural` and `herbal-natural-pr-*`, and `crossplane` in `crossplane-system`. Each role binds only its designated ServiceAccount(s).
   - Least-privilege ACL policies restrict workloads to read only their designated KV-v2 secret paths (`secret/data/poke-db/*`, `secret/data/minio`, `secret/data/argocd/*`, `secret/data/grafana`, `secret/data/portfolio/*`, `secret/data/wwsd-site/*`, `secret/data/herbal-natural/*`, `secret/data/herbal-natural-preview/*`, and `secret/data/crossplane/opentofu-state`).
   - Private GHCR images: `apps/portfolio` syncs `secret/portfolio/ghcr` (`username`, and `token`, a GitHub PAT with only `read:packages`) into the `ghcr-pull` Secret of type `kubernetes.io/dockerconfigjson` through a VSO transformation template, and the `web` Deployment lists it in `imagePullSecrets`. `portfolio-sa` is used only for Vault authentication. `apps/wwsd-site` does the same with `secret/wwsd-site/ghcr` and `wwsd-site-sa` for its `web` and `contact` Deployments.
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
  `grafana-policy`, which can read only `secret/grafana`, `portfolio-policy`, `wwsd-site-policy`, `herbal-natural-policy`, `herbal-natural-preview-policy`, and `crossplane-policy`).
- `auth_kubernetes.tf`: the `auth/kubernetes` method, its in-cluster config, and the roles `poke-db`, `minio`,
  `argocd`, `grafana`, `portfolio`, `wwsd-site`, `herbal-natural`, `herbal-natural-preview`, and `crossplane`, each bound to its designated ServiceAccount(s).
- `secrets.tf`: the baseline secrets `secret/poke-db/api`, `secret/poke-db/postgres`, `secret/minio`,
  `secret/argocd/notifications`, `secret/grafana`, `secret/portfolio/ghcr`, `secret/wwsd-site/ghcr`, `secret/wwsd-site/smtp`, `secret/herbal-natural/ghcr`, `secret/herbal-natural/wix`, `secret/herbal-natural/medusa`, `secret/herbal-natural/postgres`, `secret/herbal-natural/stripe`, `secret/herbal-natural-preview/{medusa,postgres,admin,stripe}`, and `secret/crossplane/opentofu-state`. They are **seeded once**: Terraform writes each secret only
  when it creates it, so later applies never overwrite values changed in Vault (see the rotation runbook below).
  Values are written through write-only attributes and never stored in Terraform state, which is local and git-ignored.

Seed values can be supplied through `TF_VAR_*` variables; the Ansible bootstrap passes its configured inputs from
`secrets.yml`. Unset PokeDB, MinIO, and Grafana passwords are generated randomly; Grafana's admin user defaults to
`admin`. Unset GitHub App fields and GHCR pull credentials (`TF_VAR_ghcr_username`, `TF_VAR_ghcr_token`) are
seeded as `REPLACE_ME`, to be replaced in Vault (for example
`vault kv put secret/portfolio/ghcr username=<github-user> token=<read:packages PAT>`). The two `wwsd-site` secrets are always
seeded as `REPLACE_ME` (see [Web Wizards Site Secrets](#e-web-wizards-site-secrets-appswwsd-site)).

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
  export VAULT_TOKEN="$(vault login -method=userpass -token-only username=admin)" # prompts for the password
  vault kv put -mount=secret <path> <KEY>=<VALUE>
  ```
  On the LAN you can skip the port-forward and set
  `VAULT_ADDR="https://vault.webwizardssoftware.com"`.
- **Option C: Vault Web UI**:
  - Access `https://vault.webwizardssoftware.com` (LAN or VPN only) or via port-forwarding.
  - Authenticate with the **Username** method as `admin`.
  - Navigate to **Secrets** > **secret** > `<path>` and edit secret key-values.

`vault.webwizardssoftware.com` is a public name that only the LAN may use: Blocky resolves it to the Gateway, and a
`SecurityPolicy` (`platform/vault/templates/lan-only.yaml`) answers everyone else with 403. Over the VPN, add it to
Tailscale's split DNS next to the other LAN-only names. A client that bypasses Blocky (the router fallback, or a
browser's DNS-over-HTTPS) gets the public address and may be refused; use the port-forward then.

---

#### Vault admin user

`admin` is a `userpass` user with `admin-policy`
(all KV secrets, plus the policies, auth methods and mounts Terraform manages).
Use it instead of the root token. It can edit its own policy, so protect its
password like the root token.

`terraform/vault-config` manages the login method and the policy.
`scripts/apply-terraform.sh` creates the user if it is missing, with the password
in `VAULT_ADMIN_PASSWORD` (the rebuild passes `vault_admin_password` from the
Ansible secrets), and never changes an existing one. To run the script as
`admin`, export `VAULT_TOKEN` as in Option B.

To create the user by hand or reset its password:

```bash
kubectl exec -it -n vault vault-0 -- sh -c '
  trap "rm -f ~/.vault-token" EXIT
  trap "exit 130" INT TERM
  vault login -no-print &&
  printf "New admin password: " && read -rs p && echo &&
  printf %s "$p" | vault write auth/userpass/users/admin \
    token_policies=admin-policy token_ttl=1h token_max_ttl=8h password=-'
```

`vault login` prompts for the root token; the `trap` removes the cached copy,
even if you interrupt.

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

##### D. Grafana Credentials (`platform/grafana`)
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

Alerts go to Slack through an incoming webhook. Create one at <https://api.slack.com/apps> for the channel that should
receive alerts, then add it to `secret/grafana` as the key `slack-webhook-url`. Use the Vault web UI (Option C), or
`vault kv patch`. The `vault kv put` command above replaces the whole secret, so it removes this key. Without the key,
Grafana runs normally and alerts show only in its UI. Grafana restarts when the secret changes. To test it, open
**Alerting > Contact points > slack** and send a test notification.

##### E. Web Wizards Site Secrets (`apps/wwsd-site`)
The site needs GHCR pull credentials for its two private images, and the mailbox the contact form sends through. Easiest
to enter in the Vault web UI (Option C), which keeps the app password out of shell history. Replace every key in each
secret:

| Path | Keys |
|---|---|
| `secret/wwsd-site/ghcr` | `username`, `token` (a GitHub PAT with only `read:packages`) |
| `secret/wwsd-site/smtp` | `SMTP_USERNAME` (full Google Workspace address), `SMTP_PASSWORD` (app password), `MAIL_FROM` (that mailbox or its alias), `MAIL_TO` (where leads go) |

Changing `wwsd-site/smtp` restarts `Deployment/contact`. A rebuild seeds placeholders again, so keep a copy of these values
in a password manager. After any change, submit the form once and confirm the email arrives.

##### F. Herbal Natural Secrets (`apps/herbal-natural`)

| Path | Keys |
|---|---|
| `secret/herbal-natural/ghcr` | `username`, `token` (a GitHub PAT with only `read:packages`) |
| `secret/herbal-natural/wix` | `WIX_CLIENT_ID` (the Wix headless OAuth client ID) |
| `secret/herbal-natural/medusa` | `JWT_SECRET`, `COOKIE_SECRET` (generated; changing them signs everyone out) |
| `secret/herbal-natural/postgres` | `POSTGRES_PASSWORD` (generated; letters and digits only, it goes into a URL) |
| `secret/herbal-natural/stripe` | `STRIPE_API_KEY`, `STRIPE_WEBHOOK_SECRET` (empty until set; Stripe stays off) |
| `secret/herbal-natural/minio`, `secret/herbal-natural/backup` | MinIO credentials, written by `terraform/minio-config` |
| `secret/herbal-natural-preview/{medusa,postgres,admin,stripe,minio}` | The same for PR previews; Stripe test mode only |

The shop is at `https://herbal.webwizardssoftware.com`, limited to the LAN by `templates/lan-only.yaml`; Blocky resolves
that name to the Gateway. A device using another DNS server gets the public IP and may be refused. It is also served at
`http://herbal-natural.webwizards-lab`. Member login needs `https://herbal.webwizardssoftware.com` allowed as a redirect
URL in Wix.

Merges to `main` in `JacobPotter/herbal_natural` promote themselves through `promote.yml`, once that repository has the
variables `DEPLOY_APP_ID` and `DEPLOY_ENABLED=true` and the secret `DEPLOY_APP_PRIVATE_KEY`.

**Medusa** serves its admin at `https://herbal-api.webwizardssoftware.com/app`, limited to the LAN. The one exception is
`POST /hooks/payment/stripe_stripe`, open to the internet and checked by Stripe's signature. Uploaded files are under
`/herbal-media`. Its Postgres (CloudNativePG, one instance), Redis and migration Job are in `apps/herbal-natural`.

First deployment:

1. `./scripts/apply-terraform.sh` creates the Vault secrets, MinIO bucket and users. Until it has run, the pods wait.
2. After Argo CD has synced, set up the store (safe to repeat) and create an admin:
   ```bash
   kubectl -n herbal-natural exec deploy/medusa -- node_modules/.bin/medusa exec ./src/scripts/setup.js
   kubectl -n herbal-natural exec -it deploy/medusa -- node_modules/.bin/medusa user -e <email> -p <password>
   ```
3. In the Stripe dashboard (test mode), add a webhook endpoint for
   `https://herbal-api.webwizardssoftware.com/hooks/payment/stripe_stripe` with the events
   `payment_intent.succeeded`, `payment_intent.amount_capturable_updated`, `payment_intent.payment_failed` and
   `payment_intent.partially_funded`. Put the secret key and the endpoint's signing secret in
   `secret/herbal-natural/stripe`; Medusa restarts by itself. Then run the setup command again to offer Stripe.

`postgres-backup` uploads a `pg_dump` to `s3://cluster-backups/herbal-natural/` every day. Its MinIO user can only
upload, so restoring needs credentials that can read the bucket (`backup-agent`): download a dump, then
`pg_restore --clean --if-exists -d medusa`. A restore has not been tested yet.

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
# wwsd-site   contact-smtp                  contact-smtp                  SecretSynced
# wwsd-site   ghcr-pull                     ghcr-pull                     SecretSynced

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
  | `herbal-media` | objects are readable without credentials | `herbal-natural-media` | `secret/herbal-natural/minio` | `medusa-s3` |
  | `herbal-media-previews` | objects are readable without credentials | `herbal-natural-preview-media` | `secret/herbal-natural-preview/minio` | `medusa-s3` (previews) |
  | `cluster-backups/herbal-natural/` | as `cluster-backups` | `herbal-natural-backup` (upload only) | `secret/herbal-natural/backup` | `backup-s3` |

  Each user can read and write only its own bucket, except `herbal-natural-backup`, which can only upload. A Vault secret holds `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
  `S3_ENDPOINT`, `S3_BUCKET` and `S3_REGION`. Vault is the source of each user's secret: Terraform writes a random value
  there (write-only, never in state) and sets the MinIO user from it, so a recreated user always matches Vault. To rotate
  every user: `TF_VAR_credential_version=<n+1> ./scripts/apply-terraform.sh minio-config`. For `poke-db-minio-secret`,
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
Metrics (Prometheus), logs (Loki), traces (Tempo) and frontend real-user monitoring (Faro, through Alloy) all land in
Grafana, linked to each other. The architecture, retention, conventions and how to add a target, app or alert are in
[docs/observability.md](docs/observability.md).

Prometheus runs internally in `monitoring` on `webwizards-lab-2`, scrapes itself, kube-state-metrics, node-exporter,
annotated pods and a few extra jobs, and retains 30 days (capped at 35GB) on a 40Gi PVC. Grafana uses a persistent 5Gi
PVC, with Prometheus (default), Loki and Tempo provisioned as data sources.

- Grafana provisions Node Exporter Full (`1860`), Kubernetes Global, Namespaces, Nodes, and Pods (`15757`–`15760`), and
  Blocky (`13768`) dashboards from pinned Grafana.com revisions. Blocky's query-log panels stay empty because no query
  log database is configured.
- The Git-managed **PokeDB API** dashboard shows request rate, 5xx ratio, p50/p95 latency by route, and in-flight requests.
  The API exposes `http_requests_total`, `http_request_duration_seconds`, and `http_requests_in_flight` at `/metrics`,
  with route-template labels to keep metric cardinality bounded.
- The PokeDB chart annotates API pods for scraping. Until an API image containing `/metrics` is built and promoted,
  Prometheus will discover the target but receive a 404; the dashboard has data after that release rolls out.
- **Alerts**: Rules are provisioned from `platform/grafana/values.yaml` and sent to the `slack` contact point. They cover
  Web Wizards leads that could not be emailed, the contact service being down, and platform health (node disk, pods,
  scrape targets, dropped telemetry, Postgres replication, certificates, the poke-db dead-letter queue). Alerts cannot be
  sent while the server node or its internet connection is down.
- **Grafana LAN URL**: `http://grafana.webwizards-lab` (no public route).
- **Credentials**: Synchronized from Vault (`secret/grafana`) into `grafana-admin` in namespace `monitoring`.
- **Prometheus**: Cluster-internal only; there is no external HTTPRoute.

### PokeDB Postgres (CloudNativePG)
The `cloudnative-pg` operator (`platform/cloudnative-pg`) manages the PokeDB database. `apps/poke-db/templates/postgres.yaml`
renders a `Cluster` named `postgres` (PG 16, database `poke` owned by role `poke`):

- **Production**: 2 instances, a primary and a streaming replica. CNPG promotes the replica if the primary fails.
  Both run on the single k3s node, so this protects against pod failure, not node or disk loss.
- **Previews**: 1 instance (`values-preview.yaml`).
- **AppArmor**: instances run under the runtime's default profile (`cri-containerd.apparmor.d`) and CNPG's default pod
  security context. This needs `kernel.apparmor_restrict_unprivileged_unconfined=0` on the node (`ansible/tasks/prepare-node.yml`,
  #117). Without it, the first instance dies in startup with `FATAL could not signal for checkpoint: Permission denied`.
  Leave `postgres.podSecurityContext` empty: setting it replaces CNPG's defaults, and the operator doesn't re-add
  `runAsNonRoot` or `fsGroup`.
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
- **Pre-CNPG backup**: the cutover from the old Deployment finished on 2026-12-10. A `pg_dump` of the old database is on the
  node at `/mnt/media/poke-db-pre-cnpg-202612101424.dump`. The runbook, including restore steps, is in Git history (`4e87a12`).

```bash
kubectl get cluster -n poke-db                 # instances ready, current primary
kubectl get pods -n poke-db -L cnpg.io/instanceRole   # one primary, one replica
kubectl logs -n cnpg-system deploy/cloudnative-pg
```

### Open WebUI (Local AI Interface)
Open WebUI provides a ChatGPT-compatible web interface connected to the host Ollama runtime.

- **Internal Service Endpoint**: `http://open-webui.open-webui.svc.cluster.local:8080`
- **Host Ollama Integration**: Connected to Ollama via downward API (`status.hostIP:11434`).
- **Persistent Storage**: Backed by a 10Gi RWO volume for sqlite metadata, chats, and user settings.
- **Routing**: Strictly internal LAN access via `http://open-webui.webwizards-lab`, `http://chat.webwizards-lab`, or `http://ai.webwizards-lab` (no external exposure).

---

## LAN DNS (Blocky)

`platform/dns` (Application `dns`) provides ad-blocking DNS for the whole LAN. It is stateless: there is no PVC, and all
configuration lives in `platform/dns/values.yaml`.

```mermaid
graph LR
  DHCP[Router DHCP] -->|DNS 1| Blocky
  DHCP -->|DNS 2| RouterDNS[Router DNS]
  Client[LAN client] -->|53 on 192.168.0.214| Blocky
  Blocky -->|webwizards-lab| K8sGW[k8s_gateway]
  K8sGW -->|reads| Routes[HTTPRoutes + Gateway]
  Blocky -->|other names, DNS-over-TLS| Upstream[Cloudflare / Quad9]
  RouterDNS --> Upstream
  Client -->|80/443 on 192.168.0.215| Envoy[Envoy Gateway]
```

- **Blocky** listens on UDP and TCP 53 at `192.168.0.214`, the only address in the MetalLB `dns` pool
  (`platform/metallb/values.yaml`). That pool has `autoAssign: false`, so Envoy Gateway can never take it, and the
  Service requests it with `metallb.io/address-pool: dns`. `externalTrafficPolicy: Local` keeps client IPs in Blocky's
  logs. The address is LAN-only: there is no router port-forward.
- **Filtering**: names on the `ads` denylists resolve to `0.0.0.0`; allowlist entries override them. Everything else goes
  to the DNS-over-TLS upstreams, never to CoreDNS or the router. Blocky serves queries while the lists download.
- **`*.webwizards-lab`**: Blocky forwards the zone to `k8s-gateway` (ClusterIP), which answers with the Gateway address
  (`192.168.0.215`) for any HTTPRoute hostname, including PR previews, and NXDOMAIN for unknown names. It answers A
  records only. `*.webwizardssoftware.com` still resolves through public DNS. The zone was `pttr-dev-lab` until the
  rename to `webwizards-lab`; old names now return NXDOMAIN.
- **Node names**: `webwizards-lab-1.home.arpa` (`192.168.0.213`) and `webwizards-lab-2.home.arpa` (`192.168.0.49`) are
  Blocky `customDNS` records in `platform/dns/values.yaml`, because the router can't serve local names. `home.arpa`
  (RFC 8375) is kept apart from the `webwizards-lab` zone. Keep the records in sync with `ansible/inventory/hosts.yml`
  and the router's DHCP reservations.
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
3. **Test from one client** before touching DHCP. `scripts/verify-lan-dns.sh -L` runs these checks plus the node
   records (`-L` skips the local-resolver checks, which only pass after step 5):
   ```bash
   dig @192.168.0.214 ad.doubleclick.net +short               # 0.0.0.0 (blocked)
   dig @192.168.0.214 example.com +short                      # public address (allowed)
   dig @192.168.0.214 grafana.webwizards-lab +short           # 192.168.0.215
   dig @192.168.0.214 pr-<N>.poke-db.webwizards-lab +short    # 192.168.0.215 (open preview)
   dig @192.168.0.214 nope.webwizards-lab                     # NXDOMAIN
   dig @192.168.0.214 webwizards-lab-2.home.arpa +short       # 192.168.0.49
   dig @192.168.0.214 argocd.webwizardssoftware.com +short    # public DNS answer
   dig @192.168.0.214 example.com +tcp +short                 # TCP works
   ```
4. **Router upstream.** Confirm the router's own DNS forwards to independent upstreams (ISP or public resolvers), never
   to `192.168.0.214`, or the fallback loops back into the cluster.
5. **DHCP.** Hand out `192.168.0.214` as the first DNS server and the router as the second. Check IPv6 too: if the router
   advertises its own IPv6 DNS server (RA/RDNSS or DHCPv6), clients can bypass Blocky over IPv6. Then renew client
   leases and run `scripts/verify-lan-dns.sh` (without `-L`) from a client.
6. **Keep the nodes independent.** Do not point a k3s node's resolver (`/etc/resolv.conf`, systemd-resolved, netplan
   nameservers) at Blocky. Nodes must keep resolving through the router or a public resolver, so image pulls during a
   rebuild work and CoreDNS never depends on Blocky.

#### TP-Link Archer BE3600

Menu names are from the TP-Link web UI (`http://192.168.0.1`, **Advanced** tab) and may differ slightly by firmware;
the Tether app has the same settings.

| Step | Where | Setting |
|---|---|---|
| DHCP pool | Advanced → Network → DHCP Server | The IP address pool excludes `.213`, `.214` and `.215` (MetalLB and the server node). |
| Reservations | Advanced → Network → DHCP Server → Address Reservation | `webwizards-lab-2` (its `eno1` MAC) → `192.168.0.49`; `webwizards-lab-1` → `192.168.0.213` if it isn't already. |
| Client DNS | Advanced → Network → DHCP Server | Primary DNS `192.168.0.214`, Secondary DNS `192.168.0.1`. |
| Router upstream | Advanced → Network → Internet → Advanced settings (DNS) | ISP (automatic) or public resolvers. Never `192.168.0.214`. |
| IPv6 | Advanced → IPv6 | If enabled, LAN address assignment must not hand out the router as a DNS server (RDNSS/DHCPv6), or disable LAN IPv6. `scripts/verify-lan-dns.sh` fails if a client has an IPv6 resolver. |
| Port-forward | NAT Forwarding → Port Forwarding (Virtual Servers on older firmware) | Edit the 80 and 443 entries: Device IP Address `192.168.0.215` (the Gateway VIP; type it in, it isn't a listed device). |
| DMZ | NAT Forwarding → DMZ | Disabled, or not pointing at a node: it would bypass the port-forwards. |

Save, then reconnect a client (or renew its lease) and run `scripts/verify-lan-dns.sh`.

**Rollback:** set the router as the only DHCP DNS server again and renew client leases. To stop the workload too, set
`autoSync: false` on the `dns` entry in `bootstrap/values.yaml` or remove the entry.

**Trade-offs:**

- The router fallback is unfiltered. Operating systems choose between DNS servers differently, so some queries skip
  Blocky even while it is healthy. That fallback also keeps the LAN resolving names while k3s is down or being rebuilt.
- `*.webwizards-lab` resolves through the fallback only if the router serves that zone itself.

---

## Remote Access (VPN)

`platform/tailscale` runs a Tailscale subnet router that gives tailnet devices access to `192.168.0.0/24`. Setup,
split DNS and limits are in [docs/vpn.md](docs/vpn.md).

---

## Traffic & Ingress Routing Flow

- **Public HTTPS Traffic (`*.webwizardssoftware.com`)**: Terminated on Envoy Gateway port 443 with TLS wildcard
  certificates and routed directly to backend services (`frontend:80`, `argocd-server:80`).
- **Public HTTP Redirection**: Port 80 requests for `*.webwizardssoftware.com` are upgraded via Gateway API
  `RequestRedirect` filter to `https://` with HTTP 301.
- **Web Wizards Site**: `www.webwizardssoftware.com` goes to `web`, except `/api/contact`, which goes to `contact`. The
  apex `webwizardssoftware.com` redirects (301) to the same path on `www`. While both hosts serve the maintenance
  page, production is previewed on the LAN only at `http://wwsd.webwizards-lab` (same `web`/`contact` split, real
  contact email).
- **Internal LAN Traffic (`*.webwizards-lab`)**: Routes directly on port 80 over HTTP without forced redirection.
  Names resolve through Blocky and k8s_gateway (see [LAN DNS](#lan-dns-blocky)).
- **LAN-only enforcement**: the router forwards public 80/443 to the same Gateway, so a `SecurityPolicy` limits the port
  80 listener to `lanClientCIDRs` (`platform/gateway/values.yaml`), except for the public redirect route. The HTTPS
  listener is public: never put a `*.webwizards-lab` host on a route attached to it.
- **LAN-only HTTPS**: `herbal`, `herbal-api`, `*.herbal-preview` and `vault.webwizardssoftware.com` are on the HTTPS listener with their own
  `SecurityPolicy`, and Blocky resolves them to the Gateway.

### Gateway VIP

Envoy Gateway's LoadBalancer Service gets `192.168.0.215`, the only address in the MetalLB `lan` pool
(`platform/metallb/values.yaml`). The router forwards public 80/443 to it. It is a dedicated address, not a node IP: the
Service uses `externalTrafficPolicy: Local`, so MetalLB announces the VIP from whichever node runs Envoy, and a shared
node IP would move with it once the cluster has more than one node (#125).

**Cutover from the node IP (`192.168.0.213`), one time.** Expect a short ingress outage.

1. Make sure `192.168.0.215` is outside the router's DHCP pool and unused (`ping -c1 192.168.0.215` gets no reply).
2. Merge. When the `metallb` Application is synced, `kubectl -n envoy-gateway-system get svc` shows
   `EXTERNAL-IP 192.168.0.215`, and LAN names answer with it (`dig @192.168.0.214 grafana.webwizards-lab +short`).
3. On the router, change the 80 and 443 port-forwards from `.213` to `.215` (TP-Link: NAT Forwarding → Port
   Forwarding; Virtual Servers on older firmware). Check that NAT Forwarding → DMZ doesn't point at `.213`.
4. Verify from the LAN with `scripts/verify-tls.sh -c 192.168.0.215`, and from outside (for example a phone off Wi-Fi)
   that the public hosts load.

**Rollback:** revert the commit, and point the port-forwards back to `.213`.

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
     traffic under `http://pr-<N>.poke-db.webwizards-lab` and `http://pr-<N>.poke-db.webwizardssoftware.com`.
   - Previews are served over plain HTTP. The gateway certificate covers only `*.webwizardssoftware.com` (one label),
     so `pr-<N>.poke-db.webwizardssoftware.com` has no valid certificate; HTTPS loads only after a certificate warning.
   - Removing the `preview` label or closing the PR automatically destroys the preview environment.
   - The portfolio works the same way (`bootstrap/files/portfolio-previews.yaml`): PRs in the private
     `JacobPotter/jacobpotter-portfolio` labeled `preview` get `portfolio-pr-<N>` from `apps/portfolio` with
     `values-preview.yaml`, the `pr-<N>` image, and `https://pr-<N>.jacoblpotter.me` (covered by the `*.jacoblpotter.me`
     certificate and DNS record). Because the repo is private, the generator authenticates with the Argo CD GitHub App
     through `argocd-applicationset-github-app`, synced from `secret/argocd/notifications` by `platform/argocd`; the App
     installation must include the portfolio repo with read access to pull requests. The Vault `portfolio` role also
     binds `portfolio-pr-*`, so each preview gets its own `ghcr-pull` Secret.
   - The Web Wizards site (`bootstrap/files/wwsd-site-previews.yaml`) follows the portfolio pattern: PRs in the private
     `JacobPotter/wwsd-site` labeled `preview` get `wwsd-site-pr-<N>` at `https://pr-<N>.webwizardssoftware.com`. It
     differs in two ways. Images are tagged with the PR's head commit (`sha-<7 characters>`), so every push rolls out.
     Contact form emails go to a mail catcher in the preview namespace, and the Vault role `wwsd-site-preview` can read
     only `secret/wwsd-site/ghcr`. To read the emails, run `kubectl port-forward -n wwsd-site-pr-<N> svc/mail 8025` and
     open `http://localhost:8025`.
   - Herbal Natural (`bootstrap/files/herbal-natural-previews.yaml`): PRs in the private `JacobPotter/herbal_natural`
     labeled `preview` get `herbal-natural-pr-<N>`, a full copy (storefront, Medusa, Postgres, Redis) on the LAN at
     `https://shop-<N>.herbal-preview.webwizardssoftware.com`, with the admin at
     `https://api-<N>.herbal-preview.webwizardssoftware.com/app`. DNS and the certificate cover every preview.
     Each uses about 1.5-2 GiB on the stateful node, so keep one or two open. The label is the only manual step:
     - **Admin login:** `admin@example.com`. Every preview uses the password in `secret/herbal-natural-preview/admin`; also
       `kubectl -n herbal-natural-pr-<N> get secret medusa-admin -o jsonpath='{.data.ADMIN_PASSWORD}' | base64 -d`.
       After changing it in Vault, recreate open previews.
     - **Stripe webhook:** Crossplane creates and deletes the endpoint (`docs/crossplane.md`), with the test-mode key in
       `secret/herbal-natural-preview/stripe`. Check the Medusa log after a test event: it answers `200` before
       verifying the signature.
     - **Uploaded files:** the `media-cleanup` Job deletes `herbal-media-previews/pr-<N>/` before the preview goes. If it
       fails (MinIO down, for example), Argo CD keeps the preview and retries. To skip it, remove the
       `pre-delete-finalizer.argocd.argoproj.io` finalizers from the Application.
     - If the namespace stays in `Terminating`, remove the Argo CD hook finalizer from a failed Job.

---

## App-of-Apps & Cluster Bootstrap Flow

The repository adopts the **App-of-Apps pattern** via `bootstrap/` to manage, register, and synchronize all applications declaratively.

### 1. Unified Bootstrap Deployment

`bootstrap/` is a Helm chart: every entry in `bootstrap/values.yaml` becomes an Argo CD Application pointing at a chart in
this repo. Apply the root Application once; it then manages itself and everything else, and changes to `bootstrap/` on
`main` sync automatically. Removing an entry deletes its Application but leaves the workloads running:

```bash
kubectl apply -f bootstrap/root-app.yaml
```

| Application | Chart | Namespace | Sync wave |
|---|---|---|---|
| `workload-defaults` (cluster-scoped) | `platform/workload-defaults` | `default` | -5 |
| `metallb` | `platform/metallb` | `metallb-system` | -4 |
| `envoy-gateway` (server-side apply) | `platform/envoy-gateway` | `envoy-gateway-system` | -3 |
| `vault-secrets-operator` | `platform/vault-secrets-operator` | `vault` | -2 |
| `cloudnative-pg` (server-side apply) | `platform/cloudnative-pg` | `cnpg-system` | -2 |
| `k6-operator` (server-side apply) | `platform/k6-operator` | `k6-operator` | -2 |
| `vault` (manual sync) | `platform/vault` | `vault` | -1 |
| `gateway` | `platform/gateway` | `default` | 0 |
| `dns` | `platform/dns` | `dns` | 0 |
| `tailscale` | `platform/tailscale` | `tailscale` | 0 |
| `crossplane` | `platform/crossplane` | `crossplane-system` | 0 |
| `argocd-config` | `platform/argocd` | `argocd` | 0 |
| `local-path-postgres` | `platform/local-path-postgres` | `local-path-postgres` | 0 |
| `minio` | `platform/minio` | `minio` | 0 |
| `prometheus` | `platform/prometheus` | `monitoring` | 0 |
| `grafana` | `platform/grafana` | `monitoring` | 0 |
| `loki` | `platform/loki` | `monitoring` | 0 |
| `tempo` | `platform/tempo` | `monitoring` | 0 |
| `alloy` | `platform/alloy` | `monitoring` | 0 |
| `poke-db-prod` | `apps/poke-db` + `values-prod.yaml` | `poke-db` | 1 |
| `open-webui` | `apps/open-webui` | `open-webui` | 1 |
| `portfolio-prod` | `apps/portfolio` + `values-prod.yaml` | `portfolio` | 1 |
| `wwsd-site-prod` | `apps/wwsd-site` + `values-prod.yaml` | `wwsd-site` | 1 |
| `herbal-natural-prod` | `apps/herbal-natural` + `values-prod.yaml` | `herbal-natural` | 1 |
| `maintenance` | `platform/maintenance` | `maintenance` | 1 |
| `poke-db-previews` (ApplicationSet) | `apps/poke-db` + `values-preview.yaml` | `poke-db-pr-<N>` | 1 |
| `portfolio-previews` (ApplicationSet) | `apps/portfolio` + `values-preview.yaml` | `portfolio-pr-<N>` | 1 |
| `wwsd-site-previews` (ApplicationSet) | `apps/wwsd-site` + `values-preview.yaml` | `wwsd-site-pr-<N>` | 1 |
| `herbal-natural-previews` (ApplicationSet) | `apps/herbal-natural` + `values-preview.yaml` | `herbal-natural-pr-<N>` | 1 |

Sync waves order creation only. Applications whose resources need CRDs from another Application (VSO, Gateway API)
use `SkipDryRunOnMissingResource=true` plus a retry backoff, so they converge once the CRDs exist.

**Revision history.** Every Deployment, StatefulSet and DaemonSet keeps 3 old revisions (Kubernetes defaults to 10),
which keeps the Argo CD resource tree short. `charts/common` (`common.workload`) and the upstream chart values set
`revisionHistoryLimit: 3` explicitly. `platform/workload-defaults` is a MutatingAdmissionPolicy that lowers any higher
or unset value to 3 at admission, so it also covers workloads without a chart option (Argo CD itself, Vault, VSO,
cloudnative-pg, envoy-gateway, k6-operator, and the Envoy proxies Envoy Gateway creates). Values below 3, including 0,
are left alone. Don't render a value above 3: the policy would lower it on every sync and Argo CD would
show permanent drift. `scripts/validate-charts.sh` checks this. Rollback still works through Git history and the 3
remaining rollout revisions.

To add a component: create a chart (depend on `charts/common` via `file://../../charts/common`), then add an entry to
`bootstrap/values.yaml`.

### Fresh Cluster Rebuild Runbook

Long-lived AWS resources stay in Terraform; the disposable cluster is rebuilt by Ansible (details in
[`ansible/README.md`](ansible/README.md)):

1. One time: `terraform -chdir=terraform/vault-kms apply` (KMS key, alias, IAM policy).
2. Create the encrypted secrets file: `ansible/inventory/group_vars/all/secrets.yml` from `secrets.example.yml`
   (KMS access key, TLS cert/key, optional seed values), then `ansible-vault encrypt` it.
3. `cd ansible && ansible-playbook rebuild.yml -K --ask-vault-pass`. It wipes k3s on every node, installs the server
   and joins the agents (`inventory/hosts.yml`), installs Argo CD,
   creates the bootstrap Secrets, syncs `root-bootstrap` and `vault`, initializes Vault, and applies
   `terraform/vault-config` (KV mount, policies, Kubernetes auth, baseline secrets) and `terraform/minio-config` (buckets,
   service users) with `scripts/apply-terraform.sh`.
4. Move the root token and recovery key from `.vault-keys.json` to a password manager.
5. Confirm `kubectl get vaultstaticsecrets -A` shows every secret synced and all Applications are Synced/Healthy.

To add a node without a wipe, use `ansible/join-agent.yml` (see [`ansible/README.md`](ansible/README.md)).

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
