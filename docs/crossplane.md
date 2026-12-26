# Crossplane and OpenTofu

`platform/crossplane` lets a chart create resources outside the cluster with a Terraform-compatible module. A `Workspace`
(`opentofu.m.upbound.io/v1beta1`) names the module and its variables. Crossplane's `provider-opentofu` runs it in the
cluster with OpenTofu, checks for drift every 10 minutes, and runs `tofu destroy` when the Workspace is deleted. Outputs
become a Secret in the Workspace's namespace.

State is in the shared S3 bucket (`docs/terraform-state.md`) at `crossplane/<workspace>/crossplane.tfstate`, where
`<workspace>` is the annotation `crossplane.io/external-name`. Always set it: the default is the resource's name, so the
same chart in two namespaces would share one state. State contains secrets, such as webhook signing secrets.

The `terraform/` stacks do not use Crossplane. They are applied with Terraform, because a cluster rebuild needs them before
Crossplane runs. A module used by a Workspace must be valid in both Terraform and OpenTofu.

The provider can read Secrets in every namespace (upstream's default).

## Setup (once)

The `crossplane` Application is not healthy until its Vault role and secret (steps 2 and 3) exist.

1. Create the IAM user `crossplane-opentofu`, which can only write its own state keys:
   `AWS_PROFILE=dns-paid terraform -chdir=terraform/state-backend apply`.
2. Run `scripts/apply-terraform.sh vault-config`.
3. Create the user's access key (`aws iam create-access-key --user-name crossplane-opentofu --profile dns-paid`) and put it
   in Vault at `secret/crossplane/opentofu-state`, keys `access-key-id` and `secret-access-key`.
4. Wait until the `crossplane` Application is healthy. Sync it by hand if it gave up retrying.

For the Herbal Natural previews, also:

5. Set `STRIPE_API_KEY` in `secret/herbal-natural-preview/stripe` to the Stripe **test** key. It is seeded empty.
6. `stripeWebhook.enabled` in `apps/herbal-natural/values-preview.yaml` turns the webhook on or off. When off, point a
   Stripe endpoint at each preview by hand.

## Herbal Natural previews

Each preview creates one Stripe webhook endpoint (`terraform/modules/stripe-webhook`) and deletes it when it closes. Argo CD
starts Medusa once the endpoint exists, with the signing secret from the Secret `stripe-webhook`. Never use a live key here.

- Every endpoint in a Stripe sandbox receives every event, so each open preview also sees the others' payments.
- The module comes from this repository's `main`. A change to it reaches open previews within about 10 minutes of merging.
- While previews are open, don't delete their endpoints in Stripe or point `STRIPE_API_KEY` at another sandbox. The Stripe
  provider fails on a missing endpoint, so every later run fails too, including the destroy.
- If an endpoint is replaced, Medusa keeps the old signing secret until it restarts:
  `kubectl -n herbal-natural-pr-<N> rollout restart deploy/medusa`.

## After a cluster rebuild

Vault is seeded with placeholders again, so repeat steps 3 and 5. State is not in the cluster: a preview that comes back
picks up its existing endpoint and signing secret. Its Workspace can take about 11 minutes to become ready.

If a PR closed while the cluster was down, nothing deletes its endpoint. Delete it in Stripe, and its state with
`aws s3 rm --recursive --profile dns-paid s3://webwizards-tfstate-124393376418/crossplane/herbal-natural-pr-<N>-stripe-webhook/`.

## Troubleshooting

Start with the Workspace's conditions:

```bash
kubectl -n <namespace> describe workspace.opentofu.m.upbound.io
```

Its error message ends with an `echo … | base64 -d | gunzip` command that prints the full OpenTofu output.

- **A preview has no Medusa:** the Workspace failed, usually because of a missing AWS or Stripe key. Crossplane retries by
  itself once the key is fixed. Argo CD gives up after a few failed syncs, so then sync the Application
  `herbal-natural-pr-<N>` by hand.
- **`Error acquiring the state lock`:** the provider was stopped during a run. Check that no run is active, then delete the
  `crossplane.tfstate.tflock` object next to the state.
- **`Backend configuration changed`:** restart the provider pod in `crossplane-system` after changing the state settings.
- **`cannot determine creation result`:** the provider was stopped while creating. Check in Stripe whether the endpoint
  exists; delete it if so, then remove the annotation `crossplane.io/external-create-pending` from the Workspace.
- **A closed preview's namespace stays:** its Workspace waits for `tofu destroy`, which Crossplane keeps retrying. If the
  endpoint is already gone from Stripe, the destroy cannot succeed: remove the Workspace's finalizer and delete its state
  as above.
