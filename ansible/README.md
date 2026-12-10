# Cluster rebuild (Ansible)

`rebuild.yml` turns a host into a fresh single-node k3s cluster and hands it to
Argo CD. Everything after that (MetalLB, Envoy Gateway, Vault, VSO, platform,
apps) is reconciled from Git by `bootstrap/`.

| Play | Runs on | Does |
|---|---|---|
| Preflight | this machine | Checks secrets and tools; asks you to type the host name before wiping |
| Install k3s (`k3s` tag) | `k3s_server` over SSH | **Uninstalls k3s (destroys all cluster data)**, writes `/etc/rancher/k3s/config.yaml`, installs `k3s_version`, fetches the kubeconfig to `~/.kube/cluster-gitops.yaml` |
| Bootstrap (`cluster` tag) | this machine | Installs Argo CD, creates `vault-kms-credentials` and the TLS Secret, applies and syncs `bootstrap/root-app.yaml`, syncs `vault`, initializes Vault (`vault operator init`, keys to `.vault-keys.json`), runs `scripts/apply-terraform.sh` (Terraform: `vault-config`, then `minio-config` once MinIO is up) |

Long-lived AWS resources (KMS key, IAM policy) stay in Terraform: `terraform/vault-kms`.
Vault's configuration and baseline secrets (`terraform/vault-config`) and MinIO's buckets and service users
(`terraform/minio-config`) are Terraform too; the playbook applies them.

## Postgres volumes survive a rebuild

`k3s-uninstall.sh` removes `/var/lib/rancher/k3s`, which holds the default `local-path` volumes, but it does not touch
`/home/k3s-postgres` (`postgres_storage_path`), which holds the `local-path-postgres` volumes. After a rebuild, the old
`pvc-*` directories stay there. Nothing uses them, because new volumes get new names, but they keep taking up disk.

The playbook creates the directory and does not delete anything in it, because those directories may be the only copy
of the old data. Once you know you don't need them, remove them on the node:

```bash
sudo sh -c 'ls -la /home/k3s-postgres && rm -rf /home/k3s-postgres/pvc-*'
```

## Prerequisites (this machine)

- `ansible-core` (`uv tool install ansible-core` or `brew install ansible`), `kubectl`, `jq`, `curl`, Terraform 1.11+ (`brew install hashicorp/tap/terraform`)
- SSH access to the node as `jlp5353` with your default key; sudo on the node
- The KMS key exists (`terraform -chdir=terraform/vault-kms apply`, one time)

## Secrets

```bash
cd ansible/inventory/group_vars/all
cp secrets.example.yml secrets.yml     # git-ignored
$EDITOR secrets.yml                    # KMS access key + TLS cert/key required, seed values optional
ansible-vault encrypt secrets.yml
```

Keep the vault password (and a copy of `secrets.yml`) in your password manager.

## Run

```bash
cd ansible
ansible-playbook rebuild.yml -K --ask-vault-pass                   # full rebuild (asks you to confirm the wipe)
ansible-playbook rebuild.yml -K --ask-vault-pass --skip-tags k3s   # re-run day-0 steps on the existing cluster
ansible-playbook rebuild.yml --syntax-check                        # validate
```

Afterwards:

1. `export KUBECONFIG=~/.kube/cluster-gitops.yaml` and watch `kubectl -n argocd get applications`.
2. Move the root token and recovery key from `.vault-keys.json` (repo root, git-ignored) into your password manager.
   Re-running the `cluster` tag needs that file (or `VAULT_TOKEN`) to configure an already-initialized Vault.
3. If any seed values were left empty, replace the placeholder secrets in Vault (see the README's secret runbook).

Versions (`k3s_version`, `argocd_version`) and k3s flags live in `inventory/group_vars/all/main.yml`.
