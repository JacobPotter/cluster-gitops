# HCP Terraform operator

`platform/hcp-terraform-operator` lets a chart create resources outside the cluster with Terraform. A `Workspace` and a
`Module` resource describe the run; it executes in HCP Terraform, which also keeps the state. Sensitive outputs come back
as a Secret in the same namespace (`<module>-module-outputs`).

The `terraform/` stacks do not use it. They keep their state in S3 and are applied with `scripts/apply-terraform.sh`,
because a cluster rebuild needs them before any operator runs.

## Setup (once)

1. Create an HCP Terraform organization, and an **owners team token** (Settings, Teams). An organization token cannot
   start runs. If the plan has no team tokens, use a user token.
2. Run `scripts/apply-terraform.sh vault-config`, then put the token in Vault at `secret/hcp-terraform/operator`, key
   `token`. It can manage everything in the organization, so keep nothing else there.
3. Set `stripeWebhook.organization` in `apps/herbal-natural/values-preview.yaml`. Empty turns the webhook off.

## Herbal Natural previews

Each preview creates one Stripe webhook endpoint (`terraform/modules/stripe-webhook`) in the workspace
`herbal-natural-pr-<N>-stripe-webhook`. HCP Terraform holds the Stripe test key, as a sensitive variable, and the signing
secret, in state. Never use a live key here.

Every endpoint in a Stripe sandbox receives every event, so each open preview also sees the others' payments.

HCP Terraform fetches the module from this repository's `main`, so a change to it applies only after merging, and only to
new runs.

## Troubleshooting

- **Medusa stays in `CreateContainerConfigError`:** the endpoint does not exist yet. Check
  `kubectl -n herbal-natural-pr-<N> describe workspace.app.terraform.io,module.app.terraform.io` and the run in HCP
  Terraform. The usual cause is a missing token or Stripe key.
- **A closed preview's namespace stays:** its Workspace waits for `terraform destroy`. The operator does not retry a
  failed destroy. Fix the cause, run a destroy from the HCP Terraform UI, delete the workspace there, then remove the
  finalizer from the Workspace resource. If the destroy cannot succeed, delete the endpoint in Stripe by hand first.
