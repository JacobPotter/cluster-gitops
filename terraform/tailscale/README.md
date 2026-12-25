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

1. Create the Terraform OAuth client in the admin console with the `policy_file` and `dns` scopes. Keep its secret out of git.
2. Import the live policy, so Terraform tracks it instead of creating it. The ID does not matter; `acl` is conventional. Run this from the stack's directory after `terraform init`:

   ```bash
   cd terraform/tailscale
   export TF_VAR_tailscale_oauth_client_id='<client id>'
   read -rs TF_VAR_tailscale_oauth_client_secret && export TF_VAR_tailscale_oauth_client_secret
   terraform init
   terraform import tailscale_acl.this acl
   ```

3. Run the plan. The `tailscale_acl` diff now shows every rule that `policy.hujson` would remove or change. Merge any rule you rely on into `policy.hujson` until that diff is what you intend. Never run `terraform plan -out` with the client secret in the environment and keep the file: a saved plan file contains the variable values, so delete it after use.

```bash
terraform plan
```

Apply only when you ask for it:

```bash
terraform apply
```

## Not wired in

This stack is not in `scripts/apply-terraform.sh` or `ansible/rebuild.yml`, so a cluster rebuild does not touch the tailnet policy. Add it there only after the first apply has been reviewed.
