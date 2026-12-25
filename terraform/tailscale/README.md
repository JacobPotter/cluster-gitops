# terraform/tailscale

Manages the tailnet settings that docs/vpn.md otherwise sets in the admin console:

- `policy.tf` / `policy.hujson`: the policy file (tag owners, auto-approved LAN route, grants).
- `dns.tf`: MagicDNS and split DNS for the home domains through Blocky.

Not managed here, on purpose:

- **The router's OAuth client** (docs/vpn.md, step 2) is created by hand, then stored in Vault. Terraform needs its own OAuth client to run, and that client is also created by hand.
- **Route approval.** `autoApprovers` in the policy approves `192.168.0.0/24`, so no `tailscale_device_subnet_routes` resource is needed.
- **Router auth keys.** Those stay in Vault (`secret/tailscale/subnet-router`).

Stack state is in S3, key `tailscale/terraform.tfstate`, with the `dns-paid` profile, as for the other stacks (docs/terraform-state.md).

## First run

1. Export the live policy and merge its rules into `policy.hujson`. Do not skip this: the apply replaces the whole policy.
2. Create the Terraform OAuth client in the admin console with the `policy_file` and `dns` scopes. Keep its secret out of git.
3. Run the plan. Read it carefully, especially the `tailscale_acl` diff, before any apply.

```bash
cd terraform/tailscale
export TF_VAR_tailscale_oauth_client_id='<client id>'
read -rs TF_VAR_tailscale_oauth_client_secret && export TF_VAR_tailscale_oauth_client_secret
terraform init
terraform plan
```

If the plan reports "Overwrite Protected", the live policy is not Tailscale's default. Set `overwrite_existing_policy = true`, and only after step 1 is done, rerun the plan.

Apply only when you ask for it:

```bash
terraform apply
```

## Not wired in

This stack is not in `scripts/apply-terraform.sh` or `ansible/rebuild.yml`, so a cluster rebuild does not touch the tailnet policy. Add it there only after the first apply has been reviewed.
