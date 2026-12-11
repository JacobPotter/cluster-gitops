# Cluster GitOps Infrastructure as Code (IaC) & Cloud Portability Roadmap

## 1. Executive Summary & Goals

This roadmap formalizes the phased integration of **Terraform / OpenTofu** as a foundational **Layer 0 / Layer 1 Infrastructure as Code (IaC)** provisioning layer for `cluster-gitops`.

While Argo CD excels at Layer 2 declarative Kubernetes GitOps delivery (`bootstrap/root-app.yaml`, `platform/`, and `apps/`), foundational operations—such as Day-0 cluster provisioning, declarative HashiCorp Vault configuration (retiring imperative shell scripts), MinIO S3 bucket and IAM management, external IONOS DNS automation, and GitHub CI/CD plumbing—require out-of-band management.

The primary objectives of this IaC integration are:
- **Zero-Touch Day-0 & Disaster Recovery Bootstrap**: Provision the underlying compute nodes, network CNI/CSI drivers, Gateway API CRDs, base Argo CD Helm release, and apply `bootstrap/root-app.yaml` deterministically from code.
- **Declarative HashiCorp Vault Lifecycle**: Transition from `scripts/init-vault.sh` to the official `hashicorp/vault` Terraform provider, codifying KV-v2 mounts, HCL policies, Kubernetes auth backend configurations, and KMS auto-unseal.
- **Automated S3 Object Storage Pipelines**: Declaratively provision MinIO buckets (e.g., `poke-assets`, backup targets) and IAM access policies, writing generated application credentials directly into Vault for consumption by the Vault Secrets Operator (VSO).
- **External Route53 DNS & Ingress TLS Automation**: Declaratively manage public DNS records in AWS Route53 (`terraform/dns`) and scoped cert-manager ACME DNS-01 credentials for `*.webwizardssoftware.com` and the personal domain.
- **Declarative GitHub CI/CD Plumbing**: Manage repository secrets, dispatch tokens, and Argo CD notification webhook subscriptions across `JacobPotter/poke-db` and `JacobPotter/cluster-gitops`.
- **Modular Cloud Portability for Future AWS Expansion**: Architect swappable compute and storage modules so the platform can seamlessly deploy to baremetal (`webwizards-lab-1`) or AWS (EKS, S3, Route53, KMS) without altering Layer 2 GitOps manifests.

---

## 2. Infrastructure & Compute Profiles

The platform is designed to operate seamlessly across two distinct compute profiles: the primary local **Baremetal Profile** and a future-ready **AWS Cloud Target Profile**.

| Infrastructure Dimension | Current Baremetal Profile (`webwizards-lab-1`) | Future AWS Cloud Target Profile |
| :--- | :--- | :--- |
| **Compute & Control Plane** | Dedicated baremetal host (`Intel Core i7-8700K`, 6C/12T, 32GB RAM, GTX 1070 GPU) running k3s / Talos Linux | AWS Managed EKS Control Plane + Auto-Scaling Node Groups (`m6i.xlarge` / `g4dn.xlarge` for GPU inference) |
| **Networking & Ingress** | MetalLB Layer 2 VIP (`platform/metallb`) + Envoy Gateway (`platform/envoy-gateway`, `platform/gateway`) handling `:80` / `:443` | AWS VPC (Public/Private Subnets across 3 AZs, NAT Gateways) + AWS Network Load Balancer (NLB) |
| **External DNS** | IONOS DNS API managing A and CNAME records for `*.webwizardssoftware.com` | Amazon Route53 Hosted Zones + Latency/Failover Routing policies |
| **Object Storage** | In-cluster MinIO S3 (`platform/minio/`) with persistent local disk volumes | Amazon S3 with cross-region replication, S3 versioning, and lifecycle tiering |
| **Persistent Storage (Block)**| Kubernetes `local-path` provisioner / OpenEBS backed by high-speed NVMe storage | Amazon EBS CSI Driver (`gp3` high-IOPS storage classes) |
| **Secret Management Engine** | HashiCorp Vault CE (`platform/vault` umbrella chart) with file/raft storage backend and KMS auto-unseal | HashiCorp Vault CE / HCP Vault with AWS KMS Auto-Unseal + AWS IAM Roles for Service Accounts (IRSA) |
| **Secret Synchronization** | Vault Secrets Operator (`platform/vault-secrets-operator`) syncing to native Kubernetes Secrets | Vault Secrets Operator (VSO) or AWS Secrets Manager CSI Driver |
| **CI/CD & Delivery** | GitHub Actions (`JacobPotter/poke-db`) triggering `repository_dispatch` to Argo CD | GitHub Actions with AWS OIDC authentication & cross-repo GitOps promotion |

---

## 3. Target Architecture Diagram

```mermaid
graph TD
  subgraph Layer0_1 ["Layer 0 & 1: Terraform / OpenTofu IaC Orchestration"]
    TF_Compute["Compute Module<br/>(AWS EKS, future)"]
    ANS_Bootstrap["Ansible Day-0 Rebuild<br/>(k3s, Argo CD, bootstrap Secrets, Vault init)"]
    TF_DNS["IONOS DNS Provider<br/>(A / CNAME Records & ACME Tokens)"]
    TF_Vault["Vault Provider<br/>(Policies, Roles, Auth Mounts, Initial Secrets)"]
    TF_MinIO["MinIO / S3 Provider<br/>(Buckets, IAM Users, Access Keys)"]
    TF_GH["GitHub Provider<br/>(Secrets, Dispatch PATs, Webhooks)"]
  end

  subgraph Layer2 ["Layer 2: Argo CD Root App-of-Apps & GitOps Delivery"]
    RootApp["Root Application<br/>(bootstrap/root-app.yaml)"]
    PlatformApp["platform Applications<br/>(bootstrap/values.yaml)"]
    VaultApp["vault & vault-secrets-operator<br/>(Official HashiCorp Charts)"]
    MinioApp["minio Application<br/>(platform/minio/)"]
    WorkloadApps["Workload Applications<br/>(poke-db-prod, poke-db-previews, open-webui)"]
  end

  subgraph Layer3 ["Layer 3: Runtime Sync, Networking & Workloads"]
    VSO["Vault Secrets Operator (VSO)<br/>(VaultAuth & VaultStaticSecret)"]
    EnvoyGW["Envoy Gateway :80 / :443<br/>(Gateway API & HTTPRoutes)"]
    AppPods["Application Workloads<br/>(PokeDB API, Postgres, Open WebUI)"]
  end

  ANS_Bootstrap -->|Applies Root Manifest| RootApp
  TF_DNS -->|Resolves *.webwizardssoftware.com| EnvoyGW
  TF_GH -.->|Dispatches PR Previews & Promotions| RootApp
  TF_Vault -->|Configures Policies & Auth Backends| VaultApp
  TF_MinIO -->|Creates Buckets & IAM Policies| MinioApp
  TF_MinIO -.->|Injects S3 Access Credentials| TF_Vault

  RootApp --> PlatformApp
  RootApp --> VaultApp
  RootApp --> MinioApp
  RootApp --> WorkloadApps

  VaultApp --> VSO
  VSO -->|Synchronizes Kubernetes Secrets| AppPods
  PlatformApp --> EnvoyGW
  EnvoyGW -->|Routes Public Traffic| AppPods
```

---

## 4. Phase-by-Phase Roadmap

### Phase 1: Declarative HashiCorp Vault & Day-1 Secret Pipeline

**Objective**: Eliminate manual CLI commands, ephemeral unseal files (`.vault-keys.json`), and imperative shell scripts (`scripts/init-vault.sh`) by managing Vault's internal configuration, policies, and initial secret seeding through the `hashicorp/vault` Terraform provider.

```mermaid
graph LR
  TF_Vault[Terraform: hashicorp/vault] -->|Mounts & Backends| VaultMounts[KV-v2 Mount: secret/]
  TF_Vault -->|HCL Policies| VaultPolicies[Policies: poke-db, minio, argocd]
  TF_Vault -->|K8s Auth Config| K8sAuth[auth/kubernetes Roles & Bindings]
  TF_Vault -->|Seeds Initial Secrets| SecretStore[(Vault KV Store)]
  SecretStore -->|Reconciled via VSO| AppSecrets[(Kubernetes Secrets)]
```

- **Milestone 1.1: Terraform Vault Provider & KMS Auto-Unseal**
  - Configure the `hashicorp/vault` provider to authenticate against in-cluster Vault (`https://vault.vault.svc.cluster.local:8200` or port-forwarded gateway).
  - Configure Cloud KMS (or Transit Auto-Unseal) in `platform/vault/values.yaml` to eliminate manual unseal interventions upon pod restarts.
- **Milestone 1.2: HCL Access Policies & Kubernetes Auth Engine** ✅ (`terraform/modules/vault`, applied by `terraform/vault-config`)
  - Declaratively create HCL policies via `vault_policy` resources matching production security boundaries:
    - `poke-db-policy`: Read access on `secret/data/poke-db/*` (Postgres passwords, MinIO access keys, API secrets).
    - `minio-policy`: Read access on `secret/data/minio` (`MINIO_ROOT_USER`, `MINIO_ROOT_PASSWORD`).
    - `argocd-policy`: Read access on `secret/data/argocd/*` (notifications GitHub App credentials, webhook tokens).
  - Configure `vault_auth_backend` for Kubernetes authentication (`auth/kubernetes`) and bind ServiceAccounts via `vault_kubernetes_auth_backend_role`:
    - `poke-db-sa` in `poke-db` and `poke-db-pr-*` namespaces.
    - `minio-sa` in `minio` namespace.
    - `argocd-notifications-controller` in `argocd` namespace.
- **Milestone 1.3: Baseline Secret Seeding & Script Deprecation** ✅ (`terraform/modules/vault/secrets.tf`; Vault init moved into `ansible/rebuild.yml`)
  - Manage high-entropy baseline secrets directly via `vault_kv_secret_v2` for Postgres master credentials, MinIO root credentials, and notification secrets.
  - Formally deprecate and retire `scripts/init-vault.sh` in favor of `terraform apply`.

---

### Phase 2: S3 Object Storage & MinIO Infrastructure Automation

**Objective**: Automate S3 bucket creation, lifecycle rules, IAM access policies, and application credentials in MinIO, directly injecting access keys into HashiCorp Vault for zero-touch GitOps consumption.

```mermaid
graph LR
  TF_MinIO[Terraform: aminueza/minio] -->|Provisions S3 Buckets| Buckets[Buckets: poke-assets, backups]
  TF_MinIO -->|Creates IAM Users| Users[IAM Users: poke-db-worker, backup-agent]
  TF_MinIO -->|Attaches IAM Policies| Policies[Read/Write Bucket Policies]
  TF_MinIO -.->|Writes Access Keys| VaultKV[(Vault: secret/poke-db/minio)]
  VaultKV -->|VSO Sync| K8sSecret[K8s Secret: poke-db-minio-secret]
```

- **Milestone 2.1: Declarative MinIO Bucket Provisioning** ✅ (`terraform/modules/minio/buckets.tf`)
  - Deploy and configure the MinIO Terraform provider (`aminueza/minio` or AWS S3-compatible provider).
  - Declaratively provision application and platform buckets:
    - `poke-assets`: Dedicated blob storage for Pokémon sprites, high-res artwork, and generated assets.
    - `cluster-backups`: Persistent backup target for database snapshots and etcd/state replication.
  - Define bucket lifecycle policies (e.g., automated expiration for temporary preview assets, multi-version retention for backups).
- **Milestone 2.2: MinIO IAM Policies & Service Users** ✅ (`iam.tf`, `users.tf`)
  - Create granular IAM policies (`minio_iam_policy`) restricting application workloads to their designated bucket prefixes.
  - Create dedicated IAM service users (`minio_iam_user`) for PokeDB ingestion workers and backup agents, avoiding the use of the root superuser.
- **Milestone 2.3: Automated S3 Credential Injection to Vault** ✅ (`vault_sync.tf`; synced to `poke-db-minio-secret` via `apps/poke-db/values.yaml`)
  - Write generated MinIO access keys and secret keys directly into Vault KV-v2 (`secret/data/poke-db/minio`) via Terraform.
  - Verify that the Vault Secrets Operator (`apps/poke-db/base/vault-secrets.yaml`) synchronizes `minio-secret` into application namespaces without manual intervention.

---

### Phase 3: External Route53 DNS & Automated Ingress TLS

**Objective**: Move public DNS from hand-edited IONOS records to AWS Route53 managed in Terraform, keep the apex records on the home IP with an in-cluster DDNS job (replacing DuckDNS), and issue the wildcard certificate with cert-manager's built-in Route53 DNS-01 solver.

```mermaid
graph TD
  TF_DNS[Terraform: terraform/dns] -->|Zones & records| R53[Route53: webwizardssoftware.com, personal domain]
  TF_DNS -->|Scoped IAM users| IAM[cert-manager-dns, ddns-updater]
  TF_DNS -.->|after transfer / registration| Registrar[Route53 Domains: nameservers, auto-renew]
  VaultDNS[(Vault: cert-manager/route53, dns/ddns)] -->|VSO Sync| CertManager[cert-manager]
  VaultDNS -->|VSO Sync| DDNS[DDNS CronJob in platform/dns]
  DDNS -->|UPSERT apex A| R53
  CertManager -->|ACME DNS-01 TXT| R53
  CertManager -->|Issues Wildcard TLS| SecretTLS[Secret: webwizardssoftware-tls]
```

- **Milestone 3.1: Route53 Zones, Cutover & Registrar** (`terraform/dns`, `terraform/modules/route53-zone`; runbook in `docs/route53-cutover.md`)
  - External stack with local state, like `terraform/vault-kms`; not run by `scripts/apply-terraform.sh`.
  - `webwizardssoftware.com` zone built from the full IONOS export; the `zone_export_complete` gate and `scripts/verify-dns-zone.sh -c` guard the nameserver switch at IONOS.
  - Registration transferred from IONOS with the auth code, then managed by `aws_route53domains_registered_domain` (`manage_registration`).
  - Personal domain (`personal_domain`, default `jacoblpotter.me`) registered with the CLI; its auto-created zone is adopted with an `import` block (`personal_domain_zone_id`).
- **Milestone 3.2: Declarative Records & DDNS**
  - Apex A records (TTL 300, `ignore_changes = [records]`) owned by the DDNS CronJob; `argo`, `poke-db`, `portfolio`, `*.poke-db` and `www.<personal>` are CNAMEs to their apex.
  - `vault` and `minio` stay LAN-only (no public records).
- **Milestone 3.3: ACME DNS-01 Credentials & Ingress TLS Automation**
  - IAM users `cert-manager-dns` (TXT `_acme-challenge.*` only) and `ddns-updater` (UPSERT of apex A only), narrowed with the `route53:ChangeResourceRecordSets*` condition keys. Access keys are created with the CLI and seeded once into Vault (`cert-manager/route53`, `dns/ddns`), never in Terraform state.
  - `cert-manager` ClusterIssuers with the built-in `route53` solver issue and renew `webwizardssoftware-tls` referenced in `platform/gateway/values.yaml`, without opening HTTP-01 ingress.

---

### Phase 4: Base Cluster Bootstrap & Root App-of-Apps Handoff (Ansible) — implemented

**Objective**: Provide a single-command Day-0 cluster rebuild that installs k3s, base Argo CD, and the Secrets that cannot live in Git, then triggers the Root App-of-Apps GitOps reconciliation.

**Tooling decision**: Terraform keeps long-lived resources that outlive the cluster (AWS KMS/IAM in `terraform/vault-kms`, DNS in Phase 3). The disposable cluster is rebuilt by **Ansible** (`ansible/rebuild.yml`): installing k3s is host-level work over SSH that Terraform handles poorly, and Terraform state for in-cluster resources (Argo CD release, bootstrap Secrets, Vault config) goes stale on every wipe. Networking components (MetalLB, Envoy Gateway + Gateway API CRDs) are Argo CD Applications in `bootstrap/values.yaml`, so they are not part of Day-0 at all.

```mermaid
graph TD
  TF[Terraform: terraform/vault-kms] -->|KMS key & IAM policy, long-lived| AWS[(AWS KMS)]
  ANS[Ansible: ansible/rebuild.yml] -->|SSH: uninstall/install k3s| K8sNode[k3s nodes webwizards-lab-1, webwizards-lab-2]
  ANS -->|kubectl: install| ArgoCD[Argo CD]
  ANS -->|kubectl: create| Secrets[vault-kms-credentials & TLS Secret]
  ANS -->|Applies & syncs| RootApp[bootstrap/root-app.yaml]
  RootApp -->|Waves -4..-3| Net[MetalLB & Envoy Gateway + Gateway API CRDs]
  RootApp -->|Waves -2..1| FullPlatform[VSO, Vault, Platform, MinIO & Apps]
  ANS -->|vault operator init| Vault[Vault init with KMS recovery keys]
  ANS -->|terraform apply| VaultCfg[terraform/vault-config: mount, auth, policies, seeds]
```

- **Milestone 4.1: Node provisioning** — `k3s` play: uninstall any existing k3s, write `/etc/rancher/k3s/config.yaml` (Traefik and ServiceLB disabled), install a pinned `k3s_version`, export the admin kubeconfig.
- **Milestone 4.2: Foundation networking via GitOps** — MetalLB L2 pool (`platform/metallb`) and Envoy Gateway with the `eg` GatewayClass (`platform/envoy-gateway`) are early-wave Argo CD Applications; storage uses the k3s `local-path` provisioner.
- **Milestone 4.3: Base Argo CD & deterministic handoff** — `cluster` play: install pinned Argo CD manifests, create the KMS and TLS Secrets from an Ansible Vault file, apply and sync `bootstrap/root-app.yaml`, sync `vault`, initialize Vault, and apply `terraform/vault-config`.

---

### Phase 5: GitHub CI/CD Plumbing & Multi-Repo Automation

**Objective**: Declaratively manage GitHub repository secrets, repository dispatch permissions, and Argo CD notification webhook integrations across `JacobPotter/poke-db` and `JacobPotter/cluster-gitops`.

```mermaid
graph LR
  TF_GH[Terraform: integrations/github] -->|Repository Secrets| RepoPokeDB[Repo: JacobPotter/poke-db]
  TF_GH -->|Repository Secrets| RepoGitops[Repo: JacobPotter/cluster-gitops]
  TF_GH -->|Webhook Subscriptions| ArgoNotif[Argo CD Notifications]
  RepoPokeDB -.->|repository_dispatch: promote-prod| PromoWorkflow[.github/workflows/promote.yml]
  RepoPokeDB -.->|PR labeled 'preview'| PreviewAppSet[bootstrap/poke-db-previews.yaml]
  ArgoNotif -.->|Commit Status Updates| RepoPokeDB
```

- **Milestone 5.1: Multi-Repository Secret & Variable Management**
  - Manage GitHub Actions secrets (`ARGOCD_SERVER`, `ARGOCD_AUTH_TOKEN`, `DISPATCH_PAT`) across `JacobPotter/poke-db` and `JacobPotter/cluster-gitops` using `github_actions_secret`.
  - Configure cross-repository dispatch tokens allowing PokeDB CI to trigger `.github/workflows/promote.yml`.
- **Milestone 5.2: Argo CD Notification Webhooks & GitHub App Integration**
  - Configure GitHub repository webhooks and GitHub App subscriptions matching `platform/argocd/argocd-notifications-cm.yaml`.
  - Securely inject GitHub App private keys and webhook HMAC secrets into HashiCorp Vault.
- **Milestone 5.3: Branch Protection Rules & Preview Environment Contracts**
  - Implemented for `cluster-gitops` (`terraform/github`, `terraform/modules/github`; runbook in `docs/github-ruleset.md`): a `github_repository_ruleset` on `~DEFAULT_BRANCH` requires the `validate`, `ansible` and `terraform` checks from GitHub Actions and linear history, and blocks force-push and deletion. External stack with local state; not run by `scripts/apply-terraform.sh`.
  - The dedicated `gitops-promoter-bot` GitHub App (separate from the deploy App poke-db dispatches with) is the only bypass actor; `.github/workflows/promote.yml` pushes image bumps with an App token from `actions/create-github-app-token`.
  - Still open: branch protection on `poke-db`, and codifying repository labels (e.g., `preview`) driving dynamic PR environment generation in `bootstrap/poke-db-previews.yaml`.

---

### Phase 6 (Future): Cloud Portability & AWS Target Architecture

**Objective**: Establish a fully modular, decoupled cloud provider interface enabling `cluster-gitops` to be provisioned in AWS with zero modifications to application GitOps manifests.

```mermaid
graph TD
  subgraph AWS_Cloud ["AWS Cloud Infrastructure (Layer 0 & 1)"]
    VPC[AWS VPC: Multi-AZ Subnets & NATs]
    EKS[AWS Managed EKS Cluster]
    S3[Amazon S3 Buckets: poke-assets & backups]
    R53[Amazon Route53 Hosted Zones]
    KMS[AWS KMS Key: Vault Auto-Unseal]
  end

  subgraph Shared_GitOps ["Argo CD GitOps (Layer 2 - Unchanged)"]
    RootApp[bootstrap/root-app.yaml]
    Platform[platform/]
    Apps[apps/poke-db-prod & open-webui]
  end

  VPC --> EKS
  EKS -->|Applies| RootApp
  KMS -->|Auto-Unseals| Platform
  S3 -.->|S3 API Compatible| Apps
  R53 -.->|Routes Traffic to NLB| Platform
  RootApp --> Platform
  RootApp --> Apps
```

- **Milestone 6.1: Modular AWS Compute & Network Provider (`modules/compute/aws`)**
  - Implement a swappable Terraform module provisioning an AWS VPC (3 AZs, public/private subnets) and managed AWS EKS cluster.
  - Configure AWS Node Groups with mixed instance types (`m6i.xlarge` for general workloads, `g4dn.xlarge` NVIDIA GPU instances for Ollama AI inference).
  - Implement standard output contracts matching `modules/compute/baremetal` (`cluster_endpoint`, `cluster_ca_certificate`, `auth_token`).
- **Milestone 6.2: AWS S3 & Route53 Provider Parity**
  - Provision native Amazon S3 buckets matching the MinIO interface (`poke-assets`, `cluster-backups`), utilizing IAM Roles for Service Accounts (IRSA).
  - Configure Amazon Route53 hosted zones and alias records pointing to AWS Network Load Balancers.
- **Milestone 6.3: AWS KMS Auto-Unseal & IAM Roles for Service Accounts (IRSA)**
  - Provision AWS KMS customer-managed keys (CMK) and configure Vault KMS auto-unseal in `platform/vault/values.yaml`.
  - Replace Kubernetes node-level credentials with fine-grained AWS IRSA for VSO and application pods.

---

## 5. Value & Practice Progression Matrix

| Step | Phase & Milestone | Core Technologies & Providers | Key IaC & Cloud Practice | Delivered Platform Value |
| :--- | :--- | :--- | :--- | :--- |
| **1** | **Phase 1: Declarative Vault Engine** | `hashicorp/vault`, Vault KV-v2, HCL | Declarative secret engines, RBAC policy-as-code, KMS auto-unseal | Eliminates `init-vault.sh`, prevents pod restart outages, secures credential distribution. |
| **2** | **Phase 2: MinIO S3 Automation** | `aminueza/minio`, S3 IAM, Vault KV | S3 infrastructure-as-code, automated credential pipelines, IAM least-privilege | Zero-touch S3 bucket and IAM user provisioning; automatic secret sync to VSO. |
| **3** | **Phase 3: Route53 DNS & Ingress TLS** | AWS Route53 / Route53 Domains, cert-manager, ACME | Public DNS automation, DDNS, DNS-01 challenge orchestration, wildcard TLS | Eliminates manual DNS record edits and DuckDNS; fully automated wildcard TLS for `*.webwizardssoftware.com` and the personal domain. |
| **4** | **Phase 4: Cluster Bootstrap & Handoff** | Ansible, k3s, Argo CD | Day-0 infrastructure orchestration, deterministic GitOps handoff | Rebuilds entire cluster and platform from zero with a single `terraform apply`. |
| **5** | **Phase 5: GitHub CI/CD Plumbing** | `integrations/github`, Actions, Webhooks | Multi-repo CI/CD automation, declarative permissions & secrets | Eliminates manual GitHub token setup; synchronizes promotion workflows and notifications. |
| **6** | **Phase 6: Future AWS Portability** | AWS EKS, VPC, Route53, KMS, IRSA | Cloud portability, swappable compute modules, cloud-native storage | Enables instantaneous deployment to AWS with identical Layer 2 GitOps manifests. |

---

## 6. Agile Execution Framework: Lean Flow / Scrumban

To maximize engineering throughput, eliminate non-value-adding administrative friction, and maintain rapid execution momentum as a solo engineer paired with AI, the IaC rollout adheres to a **Lean Flow / Scrumban** operating model.

### 6.1 Core Operational Principles
- **Ceremony-Free Efficiency**: Eliminates fixed sprint overhead, artificial velocity point estimations, and standup meetings. 100% of engineering bandwidth is focused directly on architecture, HCL authoring, security validation, and live reconciliation.
- **Strict Work-In-Progress (WIP) Limit (`WIP = 1`)**: The engineer focuses on exactly one phase and milestone at a time. A milestone is only marked complete after `terraform plan` produces zero unexpected drift and live reconciliation is verified.
- **AI Pair Programming Dynamic**: AI operates as an accelerated pair programmer for generating HCL schemas, crafting Vault policies, building provider configurations, and conducting pre-apply linting, while the engineer oversees architecture, credential security boundaries, and live execution.
- **Milestone-Driven Value Realization**: Every milestone provides immediate, tangible utility to the live cluster (e.g., eliminating `init-vault.sh`, provisioning S3 buckets, or automating DNS) without blocking on future cloud phases.

---

## 7. Timeline, Capacity Budget & Operational Schedule (Option C: Staged Hybrid)

### 7.1 Engineering Capacity Profile
- **Daily Availability**: 6–8 hours/day (7 days/week).
- **Weekly Capacity**: 42–56 productive engineering hours/week.
- **Total IaC Project Effort**: 140–180 engineering hours (executed across Stages 1, 3, and 4).
- **Combined Hybrid Horizon**: **~7.5 to 8.5 weeks** spanning IaC foundational enablers, PokeDB distributed systems, edge automation, and full cloud portability.

### 7.2 Project Schedule (Gantt)

```mermaid
gantt
    title Option C: Staged Hybrid Infrastructure & Distributed Systems Schedule
    dateFormat  YYYY-MM-DD
    axisFormat  Week %W
    
    section Stage 1: IaC Enablers
    IaC P1 - Vault Provider & KMS Auto-Unseal   :p1a, 2026-11-18, 2d
    IaC P1 - HCL Policies & K8s Auth Backend    :p1b, after p1a, 2d
    IaC P2 - MinIO Buckets & IAM Policies       :p2a, after p1b, 1d
    IaC P2 - S3 Credentials to Vault Pipeline   :p2b, after p2a, 2d
    
    section Stage 2: Core Distributed
    DS P1 - Static Assets & Redis Cache-Aside   :ds1a, after p2b, 4d
    DS P1 - Cache Invalidation & Stampede Guard :ds1b, after ds1a, 2d
    DS P2 - Redis Streams & Async Dispatcher    :ds2a, after ds1b, 3d
    DS P2 - Decoupled Workers & Idempotency     :ds2b, after ds2a, 4d
    DS P3 - pgvector & Ollama Embeddings        :ds3a, after ds2b, 3d
    DS P3 - Semantic Search & AI Battle Advisor :ds3b, after ds3a, 4d
    
    section Stage 3: Decoupling & Edge
    DS P4 - Protobuf Contracts & Catalog RPCs   :ds4a, after ds3b, 3d
    IaC P3 - IONOS DNS & Wildcard Ingress       :p3a, after ds3b, 4d
    DS P4 - AI & Ingest Microservices + BFF     :ds4b, after ds4a, 5d
    IaC P3 - ACME DNS-01 & Wildcard TLS         :p3b, after p3a, 4d
    IaC P5 - GitHub Actions Secrets & Webhooks  :p5a, after p3b, 4d
    DS P5 - OpenTelemetry & Jaeger Tracing      :ds5a, after ds4b, 4d
    DS P5 - Prometheus Metrics & Resiliency     :ds5b, after ds5a, 4d
    
    section Stage 4: Cloud Portability
    IaC P4 - Baremetal Compute & Base Helm CNI  :p4a, after ds5b, 5d
    IaC P4 - Argo CD Bootstrap & Root App Apply :p4b, after p4a, 3d
    IaC P6 - AWS VPC & EKS Compute Module       :p6a, after p4b, 5d
    IaC P6 - AWS S3, Route53, KMS & IRSA        :p6b, after p6a, 5d
```

### 7.3 Stage-by-Stage Milestone Breakdown

| Stage & Period | Phases & Key Milestones | Target Hours | Primary Delivered Outcomes |
| :--- | :--- | :--- | :--- |
| **Stage 1**<br>*(Nov 18 – Nov 24, 2026)* | **High-Leverage IaC Enablers**<br>- IaC Phase 1: Vault Provider Setup, KMS Auto-Unseal, HCL Policies, K8s Auth Backend<br>- IaC Phase 2: MinIO `poke-assets` Bucket, IAM Policies & S3 Credential Injection into Vault | 20–30 hrs | Vault becomes 100% declarative; eliminates `scripts/init-vault.sh`; automated S3 buckets and credentials flow seamlessly into VSO for PokeDB. |
| **Stage 2**<br>*(Nov 25 – Dec 14, 2026)* | **Core Distributed Systems Delivery**<br>- DS Phase 1: MinIO Static Assets & Redis Cache-Aside<br>- DS Phase 2: Async Ingestion & Decoupled Worker Pool<br>- DS Phase 3: GPU Vector Search & Ollama AI Advisor | 80–100 hrs | PokeDB application gains high-speed caching, async message queue ingestion, vector embeddings, and local GPU LLM streaming. |
| **Stage 3**<br>*(Dec 15 – Dec 30, 2026)* | **Advanced Decoupling & Edge Plumbing**<br>- DS Phase 4: gRPC Microservices & BFF Composition<br>- IaC Phase 3: External IONOS DNS & Automated Ingress TLS<br>- IaC Phase 5: GitHub CI/CD Plumbing & Multi-Repo Secrets<br>- DS Phase 5: OpenTelemetry Distributed Tracing & Resiliency | 50–60 hrs | Microservices communicate via binary gRPC; IONOS DNS and wildcard TLS are automated; end-to-end tracing is established. |
| **Stage 4**<br>*(Dec 31, 2026 – Jan 17, 2027)* | **Cloud Portability & Day-0 Automation**<br>- IaC Phase 4: Baremetal Compute Module & Base Argo CD Helm Root Handoff<br>- IaC Phase 6: AWS Modular VPC, Managed EKS, AWS S3, Route53 & KMS Auto-Unseal | 40–50 hrs | Cluster can be rebuilt from scratch with a single command; seamless AWS portability is achieved with identical Layer 2 GitOps manifests. |

### 7.4 Daily Operational Rhythm

| Block | Duration | Focus Area | Workflow & AI Interaction |
| :--- | :--- | :--- | :--- |
| **Block 1** | 3–4 hrs | **Architecture, HCL Design & State Engineering** | High cognitive energy. Define Terraform schemas, write HCL policies, structure module interfaces, and generate resource definitions with AI pair programming. |
| **Intermission** | 1–2 hrs | **Rest & Context Reset** | Step away from the terminal to maintain mental sharpness and strategic focus. |
| **Block 2** | 3–4 hrs | **Live Reconciliation, Security & Verification** | Execute `terraform plan` / `apply`, verify Kubernetes secret synchronization via VSO, test DNS resolution, validate disaster recovery, and update documentation. |

---

## 8. Architectural Invariants, Anti-Patterns & Work Breakdown

### 8.1 Invariants & Guardrails

1. **Strict Controller Boundaries (Separation of Concerns)**:
   - **Terraform / OpenTofu** strictly manages Layer 0/1 infrastructure: compute nodes, base networking CNI, DNS records, Vault engine configuration, MinIO S3 buckets, GitHub secrets, and the initial `bootstrap/root-app.yaml` manifest.
   - **Argo CD** strictly manages Layer 2 application delivery: all manifests in `platform/`, `apps/`, and dynamic PR preview environments (`bootstrap/poke-db-previews.yaml`).
   - **Vault Secrets Operator (VSO)** strictly manages Layer 3 runtime secret synchronization from Vault into native Kubernetes Secrets.
2. **Zero Plaintext Secrets in Version Control**:
   - No plaintext passwords, API keys, private tokens, or unseal keys may be committed to Git.
   - Terraform state must be stored in an encrypted remote backend (e.g., S3-compatible backend with SSE-KMS encryption and state locking).
3. **Idempotency & Clean State Reconciliation**:
   - Every Terraform module must be fully idempotent. Running `terraform plan` against a converged environment must produce a clean exit code with `0 to add, 0 to change, 0 to destroy`.
4. **Cloud-Agnostic Platform Abstraction**:
   - GitOps manifests inside `platform/` and `apps/` must remain cloud-agnostic. Provider-specific implementations (Baremetal MetalLB vs AWS NLB, local-path vs EBS, MinIO vs AWS S3) are abstracted at the IaC layer.

### 8.2 Anti-Patterns to Avoid

- ❌ **Controller Fighting**: Managing Kubernetes `Deployment`, `Service`, or `HTTPRoute` resources in Terraform when they are already tracked by Argo CD.
- ❌ **Imperative Bootstrap Scripts**: Relying on ad-hoc shell scripts (`scripts/init-vault.sh`, manual `mc` CLI commands) for platform lifecycle tasks.
- ❌ **Hardcoded Infrastructure Topologies**: Hardcoding baremetal IP addresses or node hostnames inside shared GitOps manifests.
- ❌ **Manual DNS Record Mutation**: Editing IONOS DNS or Route53 records via web consoles outside of Terraform state.

### 8.3 Work Breakdown & References

- **GitOps Delivery Specifications**: [`bootstrap/root-app.yaml`](../bootstrap/root-app.yaml) & [`bootstrap/values.yaml`](../bootstrap/values.yaml)
- **Platform Ingress & Gateway**: [`platform/gateway/`](../platform/gateway/), [`platform/envoy-gateway/`](../platform/envoy-gateway/), [`platform/metallb/`](../platform/metallb/)
- **Vault In-Cluster Deployment**: [`platform/vault/`](../platform/vault/) & [`platform/vault-secrets-operator/`](../platform/vault-secrets-operator/)
- **Day-0 Rebuild Automation**: [`ansible/rebuild.yml`](../ansible/rebuild.yml)
- **Distributed Systems Architecture**: [`docs/distributed-systems-roadmap.md`](distributed-systems-roadmap.md)
