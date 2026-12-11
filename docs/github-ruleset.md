# GitHub: `main` ruleset and App-token promote

`terraform/github` is an external stack, like `terraform/vault-kms` and `terraform/dns`: local state, a GitHub admin token instead of the cluster, not run by `scripts/apply-terraform.sh` and unaffected by a cluster rebuild. It manages one `github_repository_ruleset` (`terraform/modules/github/ruleset.tf`) on the default branch of `JacobPotter/cluster-gitops`:

| Rule | Value |
|---|---|
| Target | `~DEFAULT_BRANCH` (`main`) |
| Pull request | required, 0 approvals (solo repo); direct pushes are blocked explicitly, not only because they lack checks |
| Required status checks | `validate`, `ansible`, `terraform` (the job names in `.github/workflows/validate.yml`), reported by GitHub Actions (integration `15368`); not strict (the branch doesn't need to be up to date) |
| Linear history | required (merge with squash or rebase only) |
| Force-push / deletion | blocked |
| Bypass actor | the `gitops-promoter-bot` GitHub App (`promoter_app_id`, default `6138593`), `always` (covers the pull request and status check rules for promote pushes) |

The required checks are pinned to the GitHub Actions app (`checks_integration_id = 15368`), so only GitHub Actions can satisfy them. If you move a check to another CI provider, change `checks_integration_id` as well, or every PR waits for a check that can never pass.

`.github/workflows/promote.yml` pushes the `chore(deploy)` image bumps straight to `main`. `GITHUB_TOKEN` can't be a ruleset bypass actor, so the workflow mints a token for `gitops-promoter-bot` with `actions/create-github-app-token` and pushes with it. The commits are authored as `gitops-promoter-bot[bot]`. Each step marked ⛔ is a live action; run it only after an explicit go-ahead.

The promoter App is separate from the deploy App (`5647675`) that poke-db CI uses to dispatch `promote.yml`. Only the promoter App can bypass the ruleset, and its key lives only in `cluster-gitops`, so a leaked poke-db secret can't push past the `main` rules.

```bash
gh auth status                                   # needs admin on cluster-gitops
export GITHUB_TOKEN="$(gh auth token)"           # read by the github provider
REPO=JacobPotter/cluster-gitops
```

## 1. Prerequisites in `cluster-gitops` ⛔

The App-token promote fails without these, so set them up **before** merging the `promote.yml` change.

1. The `gitops-promoter-bot` GitHub App (App ID `6138593`, https://github.com/settings/apps/gitops-promoter-bot) is private, has no webhook and only **Contents: Read and write** (plus the mandatory Metadata: Read). It is installed on `cluster-gitops` only: the App's settings → Install App → `JacobPotter` → Only select repositories. If you change the permissions, accept the new ones on the installation.
2. Generate a private key (the App's settings → Private keys → Generate a private key) and keep the `.pem` outside Git, e.g. in your password manager. Then set the App ID and key in `cluster-gitops` and delete the downloaded file:

   ```bash
   gh variable set PROMOTER_APP_ID --repo "$REPO" --body 6138593
   gh secret set PROMOTER_APP_PRIVATE_KEY --repo "$REPO" < /path/to/gitops-promoter-bot.private-key.pem
   gh variable list --repo "$REPO"; gh secret list --repo "$REPO"
   ```
3. Merge settings allow a linear history: squash and/or rebase merging on, merge commits off.

   ```bash
   gh repo edit "$REPO" --enable-squash-merge --enable-rebase-merge --enable-merge-commit=false
   ```
4. The `validate`, `ansible` and `terraform` checks have run at least once on a PR, so GitHub knows the contexts (`gh pr checks <n> --repo "$REPO"`). If you rename a job in `validate.yml`, update `required_checks` in `terraform/modules/github/variables.tf` in the same PR. Otherwise every PR waits for a check that never reports.

## 2. Merge the App-token promote and test it

1. Merge the `promote.yml` change through a PR (the ruleset doesn't exist yet).
2. Test the token step with a no-op dispatch: send the tag that `apps/poke-db/values-prod.yaml` already pins, so the job stops at "No changes" without pushing:

   ```bash
   gh api "repos/$REPO/dispatches" -f event_type=promote \
     -F 'client_payload[app]=poke-db' -F 'client_payload[short_sha]=test' \
     -F 'client_payload[images][api]=<api-repo>:<current-api-tag>'
   gh run watch --repo "$REPO" "$(gh run list --repo "$REPO" --workflow promote.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
   ```
   Expect "Get GitHub App token" to pass and "No changes" in the push step. A failure here means step 1 is incomplete (variable, secret, installation or permission).
3. Let the next real poke-db release dispatch a promote. Expect a `chore(deploy): poke-db prod -> sha-…` commit on `main` authored by `<app-slug>[bot]` and pushed with the App token.

## 3. Create the ruleset in report-only mode ⛔

```bash
cd terraform/github
terraform init
terraform plan -out=tfplan
# Expect: 1 to add (module.github.github_repository_ruleset.default_branch), enforcement = "evaluate".
terraform apply tfplan
terraform output
```

If a ruleset named `main` already exists on the repo, import it instead of creating a duplicate:

```bash
gh api "repos/$REPO/rulesets" --jq '.[] | [.id, .name, .enforcement] | @tsv'
terraform import module.github.github_repository_ruleset.default_branch cluster-gitops:<ruleset-id>
```

`evaluate` reports violations under Settings → Rules → Insights without blocking anything. GitHub documents it for GitHub Enterprise. If the apply is rejected for this personal repository, apply with `-var enforcement=disabled` first, check the ruleset in Settings → Rules → Rulesets against the table above, and go straight to step 4 once step 2 has passed.

While in `evaluate`, open a test PR and merge it, and wait for one promote push. Rule Insights should show the PR merge passing and the promote push as bypassed by the App.

Confirmed on 2026-12-10: this repository's plan rejects `evaluate` (422, "upgrade to Enterprise"), so the ruleset was created `disabled`, a no-op promote dispatch succeeded with the App token, and the committed default is now `active`.

## 4. Enforce ⛔

Change the default of `enforcement` in `terraform/github/variables.tf` to `"active"` and commit it, so the stack in Git matches the live ruleset. Then:

```bash
terraform plan -out=tfplan     # Expect: 1 to change, enforcement "disabled" (or "evaluate") -> "active"
terraform apply tfplan
gh api "repos/$REPO/rulesets/$(terraform output -raw ruleset_id)" --jq '{enforcement, bypass_actors, rules: [.rules[].type]}'
```

## 5. Verify

```bash
gh api "repos/$REPO/rules/branches/main" --jq '.[].type'
# Expect: deletion, non_fast_forward, required_linear_history, pull_request, required_status_checks
```

- A direct push to `main` from your account is rejected (`GH013: Repository rule violations`).
- A force-push to `main` is rejected.
- A PR can only merge after `validate`, `ansible` and `terraform` are green, and only by squash or rebase.
- The next promote lands on `main` (the App bypasses the ruleset), and Argo CD syncs it as before.

## 6. Roll back or break glass ⛔

- Pause the rules without losing the config: `terraform apply -var enforcement=disabled`. Revert with `-var enforcement=active` (or the committed default).
- If promotes fail with `GH013` after enforcement, the App is not bypassing: check that `promoter_app_id` is the **App ID**, not the installation ID, and that the push in `promote.yml` uses the App token (checkout `token:`). Disable the ruleset until it is fixed, so releases keep flowing.
- Remove it entirely: `terraform destroy`. The pre-ruleset `promote.yml` (push with `GITHUB_TOKEN`) also works without a ruleset, so you only need to revert it if the App credentials are gone.
- If the Terraform state is lost, the ruleset can still be edited or deleted in Settings → Rules → Rulesets. Re-adopt it with the `terraform import` command from step 3.

## Notes

- State is in the S3 state bucket under `github/terraform.tfstate` (`docs/terraform-state.md`), so `terraform init` also needs the `dns-paid` AWS profile. It holds no secrets. The provider reads the token from `GITHUB_TOKEN` and never writes it to state.
- The `terraform` CI job validates this stack. Keep `terraform fmt -check -recursive terraform/` clean.
- Out of scope here: branch protection on `poke-db`, and labels as code (#73).
