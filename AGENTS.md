# Repository Guidelines

This repository contains declarative Kubernetes manifests, Argo CD configuration, and supporting infrastructure for the cluster.

## Repository layout

- `apps/` contains application workloads. Shared manifests belong in each workload's `base/`; environment-specific changes belong in `overlays/`.
- `platform/` contains cluster-wide services, routing, and platform configuration.
- `bootstrap/` contains the root Argo CD applications that register workloads and platform components.
- `terraform/` contains infrastructure-as-code modules and configuration.
- `scripts/` contains operational and project automation.
- `docs/` contains project documentation and planning material.
- `.junie/skills/` and `.claude/skills/` contain agent-specific skills; consult a relevant skill when one applies to the task.

## GitOps conventions

- Keep Kubernetes resources declarative and tracked in Git. Make changes in the owning workload or platform directory, and update its Kustomize references when adding or removing manifests.
- Keep shared defaults in `base/` and environment-specific configuration in the appropriate overlay. Follow the existing naming, labels, namespaces, and formatting in nearby manifests.
- Treat `bootstrap/` as the entry point for Argo CD-managed components; avoid duplicating resources already owned by an application or platform kustomization.
- Do not commit credentials, tokens, or other secret values. Follow the existing HashiCorp Vault and Vault Secrets Operator patterns for secret references and synchronization.
- Preserve CI-managed production image versions and other generated values unless the task specifically requires changing their source of truth.

## Validation and safety

- For Kubernetes manifest changes, render each affected Kustomize target with `kubectl kustomize <directory>` and review the resulting resources.
- For Terraform changes, run `terraform fmt -check -recursive terraform/` and validate the affected configuration when its prerequisites are available.
- For shell script changes, run `bash -n <script>` and review the script's effects before execution.
- Do not apply manifests to a live cluster or run Terraform apply unless explicitly requested.
- Keep changes scoped to the requested work and preserve unrelated working-tree changes.