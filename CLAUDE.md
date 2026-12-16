# Repository Guidelines

This repository contains declarative Kubernetes manifests, Argo CD configuration, and supporting infrastructure for the cluster.

## Repository layout

- `apps/` contains application workloads, one Helm chart per workload. Shared defaults belong in the chart's `values.yaml`; environment-specific changes belong in `values-<env>.yaml`.
- `charts/common/` is a Helm library chart with shared named templates (`common.workload`, `common.httproutes`, `common.vault`, `common.configmap`, labels). Every app and platform chart depends on it via `file://`.
- `platform/` contains cluster-wide services, routing, and platform configuration as Helm charts. Third-party components (Vault, Vault Secrets Operator) are umbrella charts that pin the upstream chart in `Chart.yaml`.
- `bootstrap/` is the App-of-Apps Helm chart: every entry in `bootstrap/values.yaml` becomes an Argo CD Application. `bootstrap/root-app.yaml` is applied by hand once on a fresh cluster.
- `terraform/` contains long-lived infrastructure that outlives the cluster (AWS KMS/IAM for Vault auto-unseal; DNS later).
- `ansible/` rebuilds the disposable cluster: `rebuild.yml` installs k3s, Argo CD, the bootstrap Secrets, applies the root app, and initializes Vault. Its secrets live in `ansible/inventory/group_vars/all/secrets.yml` (git-ignored, ansible-vault encrypted); never commit that file.
- `scripts/` contains operational and project automation.
- `docs/` contains project documentation and planning material.
- `.junie/skills/` and `.claude/skills/` contain agent-specific skills; consult a relevant skill when one applies to the task.

## GitOps conventions

- Keep Kubernetes resources declarative and tracked in Git. Make changes in the owning chart. To register a new chart with Argo CD, add an entry to `bootstrap/values.yaml`.
- Keep shared defaults in `values.yaml` and environment-specific configuration in `values-<env>.yaml`. Prefer the `charts/common` helpers for Deployments, Services, PVCs, HTTPRoute pairs, and VaultAuth/VaultStaticSecret resources; write a plain template only when a resource does not fit them. Follow the existing naming, labels, and formatting in nearby charts.
- Workloads keep 3 old revisions (`revisionHistoryLimit: 3`): `common.workload` sets it, upstream umbrella charts set it in their values, and `platform/workload-defaults` caps everything else at admission. Never render a value above 3 (it would show as permanent Argo CD drift); when adding an upstream chart, set its revision history option to 3 if it has one.
- Do not hard-code namespaces in templates; Argo CD sets the release namespace from the Application destination.
- Go-template content meant for Argo CD itself (ApplicationSet templates, notification templates) lives under the chart's `files/` and is loaded with `.Files.Get` so Helm does not evaluate it.
- Commit `Chart.lock`; vendored dependency archives (`charts/*.tgz`) are git-ignored and Argo CD rebuilds them.
- Treat `bootstrap/` as the entry point for Argo CD-managed components; avoid duplicating resources already owned by another chart.
- Do not commit credentials, tokens, or other secret values. Follow the existing HashiCorp Vault and Vault Secrets Operator patterns for secret references and synchronization.
- Preserve CI-managed production image versions and other generated values unless the task specifically requires changing their source of truth.

## Validation and safety

- For Kubernetes manifest changes, run `scripts/validate-charts.sh [output-dir]` (dependency build, lint, and render of every chart with each `values-<env>.yaml`) and review the rendered resources of the affected charts. For a single chart: `helm dependency build <chart> && helm template <name> <chart> -n <namespace> -f <chart>/values-<env>.yaml`.
- For Terraform changes, run `terraform fmt -check -recursive terraform/` and validate the affected configuration when its prerequisites are available.
- For shell script changes, run `bash -n <script>` and review the script's effects before execution.
- For Ansible changes, run `ansible-playbook rebuild.yml --syntax-check` and `ansible-lint rebuild.yml` from `ansible/`. Never run `rebuild.yml` without an explicit request: its `k3s` tag wipes the cluster.
- Do not apply manifests to a live cluster or run Terraform apply unless explicitly requested.
- `ssh ww-user@<node> sudo …` is root on the node. Read-only checks are fine; anything that changes a node (packages, files, services, reboots) needs an explicit request, and prefer making the change in `ansible/` so it is tracked in Git.
- Keep changes scoped to the requested work and preserve unrelated working-tree changes.

## Pull requests and comments

Open pull requests, and write PR and issue comments, as the `webwizards-claude` bot in this repository and the projects
it deploys (`poke-db`, `wwsd-site`, `jacobpotter-portfolio`): `gh-bot git push -u origin HEAD`, then
`gh-bot gh pr create ...` / `gh-bot gh pr comment ...`. The owner then approves the bot's PR. Commits keep your git
identity. Never approve or merge with the bot. If `gh-bot` fails, stop and say why instead of using your own `gh`.
Details: `docs/github-bot.md`.

## Credentials from 1Password (`op`)

Agents may read only the credentials listed here from 1Password, and only through the listed helper:

- **Ansible vault password**: from `ansible/`, pass `--vault-password-file ../scripts/ansible-vault-pass` instead of `--ask-vault-pass`. The script runs `op read` (default reference `op://cluster/ansible-vault/password`, overridable with `ANSIBLE_VAULT_OP_REF`). For example: `ansible-playbook join-agent.yml --vault-password-file ../scripts/ansible-vault-pass`.

- **`webwizards-claude` GitHub App key**: only through `scripts/gh-bot` (`gh-bot gh ...`, `gh-bot git ...`), which
  reads `op://cluster/webwizards-claude/app-id` and `pem` (the private key), signs with them and mints a one-repo token. See
  `docs/github-bot.md`.

Rules:

- Pipe a secret straight into the program that needs it (a password file, stdin or `op run`). Never print it, echo it, write it to a file, or put it on a command line, in a commit, a PR, or a log.
- Being able to read a credential doesn't authorize using it. Running a playbook still needs an explicit request, and `rebuild.yml` still never runs unasked (see Validation and safety).
- Nodes have no sudo password: `ww-user` is key-only with passwordless sudo and a locked password (`ansible/users.yml`), so don't pass `-K`. A new host needs one `users.yml -K` run with its installer password first; that run is for the user.
- If `op` fails (locked, signed out, item missing), stop and tell the user. Don't fall back to `--ask-vault-pass` prompts or other sources.
- Don't read credentials from anywhere else (Kubernetes Secrets, Vault, `ansible/inventory/group_vars/all/secrets.yml`) unless the user asks. Add a credential to this list only when the user names it.
