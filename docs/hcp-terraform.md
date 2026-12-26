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
3. Set `STRIPE_API_KEY` in `secret/herbal-natural-preview/stripe` to the Stripe **test** key. It is seeded empty, and
   without it every run fails.
4. Set `stripeWebhook.organization` in `apps/herbal-natural/values-preview.yaml`. Empty turns the webhook off.

## Herbal Natural previews

Each preview creates one Stripe webhook endpoint (`terraform/modules/stripe-webhook`) in the workspace
`herbal-natural-pr-<N>-stripe-webhook`. HCP Terraform holds the Stripe test key, as a sensitive variable, and the signing
secret, in state. Never use a live key here.

Every endpoint in a Stripe sandbox receives every event, so each open preview also sees the others' payments.

HCP Terraform fetches the module from this repository's `main`, so a change to it applies only after merging, and only to
new runs. Changing the `stripeWebhook` events or the URL starts a new run in every open preview.

While previews are open, don't delete their endpoints in Stripe or point `STRIPE_API_KEY` at another sandbox. The Stripe
provider fails on a missing endpoint, so every later run fails too, including the destroy.

If an endpoint is replaced, its signing secret changes and Medusa keeps the old one until it restarts:
`kubectl -n herbal-natural-pr-<N> rollout restart deploy/medusa`.

## Before a cluster rebuild

A rebuild deletes the `Workspace` resources without a `terraform destroy`, and the operator does not adopt a workspace that
already exists. A preview that comes back would leave its endpoint and HCP workspace behind when it closes.

1. Remove the `preview` label from every open Herbal Natural PR, and wait until the `herbal-natural-pr-<N>` namespaces are
   gone. If the cluster is already lost, run a destroy for each `herbal-natural-pr-<N>-stripe-webhook` workspace in the HCP
   Terraform UI, then delete the workspace.
2. Rebuild. Vault is seeded with placeholders again, so repeat steps 2 and 3 of the setup.
3. Put the labels back.

## Troubleshooting

- **Medusa stays in `CreateContainerConfigError`:** the endpoint does not exist yet. Check
  `kubectl -n herbal-natural-pr-<N> describe workspace.app.terraform.io,module.app.terraform.io` and the run in HCP
  Terraform. The usual cause is a missing token or Stripe key. The operator does not retry a failed run. Fix the cause,
  wait 5 minutes for the operator to update the workspace's variables, then start a new run:

  ```bash
  kubectl -n herbal-natural-pr-<N> patch module.app.terraform.io stripe-webhook --type=merge \
    -p "{\"spec\":{\"restartedAt\":\"$(date -u +%FT%TZ)\"}}"
  ```

  Argo CD then restores `restartedAt`, which can start a second run that changes nothing.
- **The preview has no region or shipping options:** Medusa waited more than 30 minutes, so the sync failed before the
  `medusa-setup` Job. Once Medusa runs, sync the Application `herbal-natural-pr-<N>` by hand in Argo CD.
- **A closed preview's namespace stays:** its Workspace waits for `terraform destroy`. The operator does not retry a
  failed destroy. Fix the cause, run a destroy from the HCP Terraform UI, then delete the workspace there. If the endpoint
  is already gone from Stripe, the destroy cannot succeed: delete the workspace without it. If the destroy fails for
  another reason, delete the endpoint in Stripe by hand first. The operator releases the Workspace resource within
  5 minutes of the workspace being deleted; if it does not, remove the finalizer.
