# Terraform state in S3

Every Terraform root in `terraform/` keeps its state in one S3 bucket in the paid AWS account. Locking uses S3 lock files, with no DynamoDB table. This page covers what lives where, how locking and recovery work, and the one-time runbook that moves the existing local state into the bucket.

Each step marked ⛔ changes live state or creates AWS resources. Only the owner runs those steps.

## What lives where

Bucket `webwizards-tfstate-124393376418` in account `124393376418`, region `us-east-2`, created by `terraform/state-backend`.

| Config | State key | Backend credentials | Provider credentials and inputs |
|---|---|---|---|
| `state-backend` | `state-backend/terraform.tfstate` | profile `dns-paid` | `AWS_PROFILE=dns-paid` |
| `github` | `github/terraform.tfstate` | profile `dns-paid` | `GITHUB_TOKEN` (e.g. `$(gh auth token)`) |
| `vault-kms` | `vault-kms/terraform.tfstate` | profile `dns-paid` | `AWS_PROFILE=terraform-process`, which reaches the **free-tier** account through `aws configure export-credentials --profile default` (the provider sets no profile and has no account guard; see [AWS credentials](#aws-credentials)) |
| `vault-config` | `vault-config/terraform.tfstate` | profile `dns-paid` | `VAULT_ADDR`, `VAULT_TOKEN` (Vault port-forward). All `TF_VAR_*` seeds are optional |
| `minio-config` | `minio-config/terraform.tfstate` | profile `dns-paid` | `VAULT_ADDR`, `VAULT_TOKEN`, plus a MinIO port-forward on `127.0.0.1:19000` (`TF_VAR_minio_server` overrides it) |
| `dns` | `dns/terraform.tfstate` | profile `dns-paid` | `AWS_PROFILE=dns-paid`, `TF_VAR_home_ip` (required) |
| `tailscale` | `tailscale/terraform.tfstate` | profile `dns-paid` | `TF_VAR_tailscale_oauth_client_id`, `TF_VAR_tailscale_oauth_client_secret` (Tailscale OAuth client, scopes `policy_file` and `dns`) |

Crossplane keeps the state of the modules it runs in the same bucket, under `crossplane/` (`docs/crossplane.md`). Its IAM user, `crossplane-opentofu` in `state-backend`, can write only there.

Each `backend "s3"` block hardcodes `bucket`, `key`, `region` and `profile = "dns-paid"`, because backend blocks can't use variables. An explicit `profile` takes precedence over `AWS_PROFILE`, so the backend always reaches the paid account. This matters for `vault-kms`, whose provider runs in the free-tier account, and for `github`, `vault-config` and `minio-config`, which don't otherwise use AWS. `allowed_account_ids = ["124393376418"]` in every backend block refuses any other account.

**Assumption:** every operator machine has a working `dns-paid` profile, and `aws login --profile dns-paid` refreshes it when it expires. This now applies to every stack, including `scripts/apply-terraform.sh` and therefore `ansible/rebuild.yml`. Refresh the `dns-paid` session before a cluster rebuild, or the script's `terraform init` fails.

### Bucket settings

| Setting | Value | Why |
|---|---|---|
| Versioning | Enabled | Every state write keeps the previous version (see [Recover a previous state version](#recover-a-previous-state-version)). |
| Noncurrent versions | Kept at least 90 days, and the newest 10 per key never expire | Trimmed to keep storage minimal. 90 days covers noticing and undoing a bad apply, and the 10-version floor means a stack that is rarely touched never loses its recent history to age alone. |
| Incomplete multipart uploads | Aborted after 7 days | Housekeeping. |
| Encryption | SSE-S3 (`AES256`), and `encrypt = true` in every backend | Free and automatic. SSE-KMS would add a monthly key charge and a key policy to maintain. It would only protect against principals in this single-operator account who can already read the bucket. |
| Block Public Access | All four on | |
| Object ownership | `BucketOwnerEnforced` (ACLs disabled) | Only IAM and the bucket policy grant access. |
| Bucket policy | Denies every request with `aws:SecureTransport = false` | TLS only. |
| `prevent_destroy` | On the bucket | `terraform destroy` and any change that would replace the bucket fail. |

State contains secrets (for example from `terraform/dns/iam.tf` and Vault). Treat the bucket, any downloaded state version and any local backup as secret. Never commit them; `*.tfstate*` stays git-ignored.

## How locking works

`use_lockfile = true` makes Terraform create `<key>.tflock` (for example `dns/terraform.tfstate.tflock`) next to the state with a conditional write before any operation that can write state (`plan`, `apply`, `import`, `state …`), and delete it afterwards. A second run against the same key fails with `Error acquiring the state lock` and prints the lock ID, who holds it and since when. This needs Terraform 1.10 or later, and every root now requires at least that. `vault-config` and `minio-config` already required 1.11.

If a run crashes and leaves the lock behind, first make sure nobody else is running Terraform against that stack. Then remove the lock from that stack's directory:

```bash
terraform force-unlock <LOCK_ID>        # LOCK_ID from the error message
```

Each stack has its own key and therefore its own lock, so different stacks can run in parallel.

Plans from any checkout or worktree now read the live state. A plan in a feature worktree is no longer wrong, but it still takes the lock while it runs.

## Recover a previous state version

Use this when a bad apply, a broken manual `state` edit or an accidental overwrite leaves a stack's state wrong. Nobody may run Terraform against the stack while you do this.

1. List the versions of that key (newest first) and pick the last good one by its `LastModified`:

   ```bash
   aws s3api list-object-versions --profile dns-paid \
     --bucket webwizards-tfstate-124393376418 --prefix dns/terraform.tfstate \
     --query 'Versions[?Key==`dns/terraform.tfstate`].[VersionId,LastModified,IsLatest,Size]' --output table
   ```

2. Make that version current again by copying it over itself. Nothing is downloaded, and the bad version stays in history as a noncurrent version:

   ```bash
   aws s3api copy-object --profile dns-paid \
     --bucket webwizards-tfstate-124393376418 --key dns/terraform.tfstate \
     --copy-source 'webwizards-tfstate-124393376418/dns/terraform.tfstate?versionId=<VERSION_ID>' \
     --server-side-encryption AES256
   ```

3. From the stack's directory, run `terraform plan` and read it carefully. Anything created after that version is now missing from state and shows as "to add". Adopt it with `terraform import` instead of applying a create.

To restore from a file instead (for example a local backup), run `terraform state pull > /secure/place/current.tfstate` first as a safety copy, then `terraform state push <file>`. `state push` refuses a different lineage or a lower serial, and needs `-force` to restore an older version. Only use `-force` once you are sure the file is the right state for this stack.

## Runbook: migrate local state into S3 ⛔

### Before you start

- **Run this from the main checkout (`~/GolandProjects/cluster-gitops`), not from a worktree.** The existing local state files live only there. After this PR merges, take the step 0 baselines in that checkout, then update `main` there (`git switch main && git pull --ff-only`, keeping your uncommitted work aside as you normally would) and run every later command from it. A worktree has no local state to migrate. If you migrate from one, the S3 key stays empty, and the next plan from there would try to create everything again.
- Terraform ≥ 1.11 (`terraform version`; CI uses 1.17.x).
- `aws sts get-caller-identity --profile dns-paid` shows account `124393376418`. If it fails, run `aws login --profile dns-paid`.
- No one else runs Terraform during the migration. **Don't apply PR #150 (DMARC/IONOS cleanup) while migrating `dns`** (see [PR #150](#pr-150-and-other-open-terraform-changes)).
- Before migrating each stack, save an offline copy of its local state outside the repository, readable only by you, for example `install -m 600 terraform/dns/terraform.tfstate ~/tfstate-backup/dns.tfstate` (after `mkdir -m 700 -p ~/tfstate-backup`). Terraform does not delete the local file during migration, but you delete it at the end of each step. Keep the backups until everything has run cleanly from S3 for a while, then delete them.

Order, lowest risk first: `state-backend` (new and tiny), `github` (one ruleset, easy to re-import), `vault-kms` (key, alias and one policy; the key has `prevent_destroy`), `vault-config`, `minio-config`, and `dns` last (most resources, public DNS, IAM). The S3 backend, which is built into Terraform, first uses the `dns-paid` profile in step 2, where a failure costs nothing.

**The rule for every stack:** after `terraform init -migrate-state`, `terraform plan` must show `No changes.`. Only then delete the local `terraform.tfstate*`. If it shows anything else, don't apply. Go back to local state ([If a migration is interrupted](#if-a-migration-is-interrupted)) and find out why.

#### AWS credentials

The AWS provider these stacks use (5.100.0) **cannot read `aws login` sessions**: a profile that only has a login session fails with `No valid credential sources found`. Found during the migration on 2026-12-10:

- `dns-paid` works for both the S3 backend and the `dns` provider because it also has keys in `~/.aws/credentials`.
- The free-tier profiles (`default`, `dev`) only have login sessions, so `vault-kms` uses the `terraform-process` profile instead. It is a `credential_process` wrapper around `aws configure export-credentials --profile default --format process`, which the provider can read.
- If `terraform-process` fails with `No valid credential sources found` or an expired session, refresh the session it wraps with `aws login --profile default`.

### 0. Baseline, before you pull `main`

A stack whose config already disagrees with live infrastructure won't show `No changes.` after migration either, and then you can't tell drift from a bad migration. So, while the main checkout is still on the commit **before** this PR, run `terraform plan` once in each of the five stacks, with the environment from its block in step 3 (skip the `install`, `init`, `rm` lines). Each must show `No changes.`. Resolve any stack that doesn't before migrating it.

This has to happen before the pull: afterwards, each stack's `.terraform/` still points at the local backend while the config says S3, so a plain `terraform plan` stops with "Backend initialization required" until you run `terraform init -migrate-state`.

Then update `main` and continue.

### 1. Create the bucket ⛔

The `state-backend` config already contains its final `backend "s3"` block. That block can't be used before the bucket exists, so the first apply runs on local state through a temporary `backend_override.tf`. The file is git-ignored and you delete it in step 2. This way the committed config is already final: no block has to be uncommented later, and nothing is left to commit afterwards.

```bash
cd ~/GolandProjects/cluster-gitops/terraform/state-backend
export AWS_PROFILE=dns-paid
printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
terraform init
terraform plan -out=tfplan
# Expect: Plan: 7 to add, 0 to change, 0 to destroy
#   aws_s3_bucket.state (webwizards-tfstate-124393376418), versioning, SSE-S3,
#   public access block, ownership controls, lifecycle, bucket policy.
terraform apply tfplan
rm tfplan
```

If the apply fails with `BucketAlreadyExists`, someone else took the name. Stop: the name is hardcoded in every backend block, so it has to change in a new PR.

### 2. Move the bootstrap state into the bucket ⛔

```bash
cd ~/GolandProjects/cluster-gitops/terraform/state-backend
export AWS_PROFILE=dns-paid
rm backend_override.tf
terraform init -migrate-state
# "Do you want to copy existing state to the new backend?"  -> yes
terraform plan                  # must show: No changes.
rm terraform.tfstate terraform.tfstate.backup
```

Delete the local files only after `No changes.`. A `terraform.tfstate.backup` may not exist here; that is fine.

### 3. Migrate each stack ⛔

Run each block in a new shell from the main checkout, so environment variables don't leak from one stack to the next. Each block follows the same pattern:

1. Back up the local state.
2. Migrate, answering `yes`.
3. Plan (must show `No changes.`).
4. Delete the local `terraform.tfstate*`.

#### 3a. github

```bash
cd ~/GolandProjects/cluster-gitops/terraform/github
export GITHUB_TOKEN="$(gh auth token)"
install -m 600 terraform.tfstate ~/tfstate-backup/github.tfstate
terraform init -migrate-state   # copy existing state to the new backend? yes
terraform plan                  # No changes.
rm terraform.tfstate terraform.tfstate.backup
```

#### 3b. vault-kms

The provider uses the free-tier account from `AWS_PROFILE`, and the backend uses `dns-paid` from its own block. Use the `terraform-process` profile ([AWS credentials](#aws-credentials)), and check the account before planning. It must **not** be `124393376418`.

```bash
cd ~/GolandProjects/cluster-gitops/terraform/vault-kms
export AWS_PROFILE=terraform-process   # if it fails: aws login --profile default
aws sts get-caller-identity --query Account --output text   # the free-tier account
install -m 600 terraform.tfstate ~/tfstate-backup/vault-kms.tfstate
terraform init -migrate-state   # yes
terraform plan                  # No changes.
rm terraform.tfstate terraform.tfstate.backup
```

A plan against the wrong account shows the key and alias as new. That is the cue to stop, not to apply.

#### 3c. vault-config

This stack needs Vault reachable and a token. `scripts/apply-terraform.sh` sets these up for an apply, but it applies, so do it by hand here. Use the current cluster kubeconfig (`export KUBECONFIG=~/.kube/cluster-gitops.yaml` after a rebuild).

```bash
cd ~/GolandProjects/cluster-gitops/terraform/vault-config
kubectl -n vault port-forward svc/vault 18200:8200 >/dev/null &   # stop it with: kill %1
export VAULT_ADDR=http://127.0.0.1:18200
export VAULT_TOKEN=...          # root token, e.g. .root_token from .vault-keys.json; never echo it
install -m 600 terraform.tfstate ~/tfstate-backup/vault-config.tfstate
terraform init -migrate-state   # yes
terraform plan                  # No changes.
rm terraform.tfstate terraform.tfstate.backup
kill %1
```

The `TF_VAR_*` seed variables are all optional and only used when a secret is first created. Leave them unset; they do not affect a plan against existing secrets.

#### 3d. minio-config

```bash
cd ~/GolandProjects/cluster-gitops/terraform/minio-config
kubectl -n vault port-forward svc/vault 18200:8200 >/dev/null &
kubectl -n minio port-forward svc/minio 19000:9000 >/dev/null &   # matches the default minio_server
export VAULT_ADDR=http://127.0.0.1:18200
export VAULT_TOKEN=...
install -m 600 terraform.tfstate ~/tfstate-backup/minio-config.tfstate
terraform init -migrate-state   # yes
terraform plan                  # No changes.
rm terraform.tfstate terraform.tfstate.backup
kill %1 %2
```

#### 3e. dns

Make sure no apply of PR #150 is in progress or planned for the duration.

```bash
cd ~/GolandProjects/cluster-gitops/terraform/dns
export AWS_PROFILE=dns-paid
export TF_VAR_home_ip="$(curl -fsS https://checkip.amazonaws.com)"   # required; ignored after creation
install -m 600 terraform.tfstate ~/tfstate-backup/dns.tfstate
terraform init -migrate-state   # yes
terraform plan                  # No changes.
rm terraform.tfstate terraform.tfstate.backup
```

### 4. Verify

```bash
aws s3 ls s3://webwizards-tfstate-124393376418/ --recursive --profile dns-paid
# Expect six keys:
#   dns/terraform.tfstate  github/terraform.tfstate  minio-config/terraform.tfstate
#   state-backend/terraform.tfstate  vault-config/terraform.tfstate  vault-kms/terraform.tfstate
# and no *.tflock while nothing is running.

ls ~/GolandProjects/cluster-gitops/terraform/*/terraform.tfstate*   # expect: no matches
```

To watch a lock appear, start a plan in the `dns` stack, which spends a few seconds refreshing, and list its prefix from a second terminal while it runs:

```bash
# terminal 1 (env from 3e)
cd ~/GolandProjects/cluster-gitops/terraform/dns && terraform plan
# terminal 2
while sleep 1; do aws s3 ls s3://webwizards-tfstate-124393376418/dns/ --profile dns-paid; done
# Expect terraform.tfstate.tflock while terminal 1 runs, gone afterwards.
```

A second `terraform plan` in the same stack, started while the first runs, should fail with `Error acquiring the state lock`.

### If a migration is interrupted

`terraform init -migrate-state` only copies. It reads the local file, writes the S3 object in a single PUT and records the new backend in `.terraform/terraform.tfstate`. It never deletes or edits your local `terraform.tfstate`, and you only delete that after a clean plan. So the local file (and your backup) is always the source of truth until the end of a step.

- **Stopped before answering `yes`, or init failed (credentials, network):** nothing was written to S3. Fix the cause and rerun `terraform init -migrate-state`.
- **Stopped after `yes`:** the S3 object either exists in full or not at all. Rerun `terraform init -migrate-state`. If Terraform reports existing state in the new backend and asks whether to overwrite it, answer `yes` only if nothing has been applied to this stack since you started the step (the local file is still the newest state). Then continue with the plan.
- **Post-migration plan is not `No changes.` although the step 0 baseline was:** don't apply and don't delete anything. Check `terraform state list` against your backup, and go back to local state as described next.
- **Going back to local state for one stack:** the local `terraform.tfstate` is still in place until you delete it. In that stack's directory, create the same git-ignored override and reinitialise without migrating:

  ```bash
  printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
  terraform init -reconfigure      # uses the local terraform.tfstate again
  terraform plan                   # back to the baseline
  ```

  Delete the half-migrated S3 object for that key later (`aws s3 rm …`; versioning keeps a copy), then remove the override and retry.
- **A lock is left behind:** `terraform force-unlock <LOCK_ID>` from that stack's directory, once you are sure nothing else is running.

## PR #150 and other open Terraform changes

PR #150 (`fix/dns-dmarc-ionos-cleanup`) changes `terraform/dns`. Apply it either before or after this migration, but not while `dns` is being migrated:

- **Applied before the migration:** it uses the local state in the main checkout, as today. Take the step 0 baseline for `dns` after that apply; it should show `No changes.`.
- **Applied after the migration:** it uses the S3 state. Merge it to `main` first and apply from the main checkout. Never apply it from its own worktree (`cluster-gitops-dmarc`): until that branch includes this change, it has no backend block and no local state, so Terraform would plan to create the whole zone.

The same applies to any branch created before this change. Rebase it onto `main` before running `plan` or `apply` from it.

## Adding a new stack

Copy a `backend.tf` from an existing stack, change only `key` to `<stack>/terraform.tfstate`, require Terraform ≥ 1.10 in `versions.tf`, and add the stack to the `terraform` job in `.github/workflows/validate.yml`.
