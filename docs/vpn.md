# VPN (Tailscale subnet router)

`platform/tailscale` (Application `tailscale`) advertises the home LAN, `192.168.0.0/24`, to your tailnet. Devices
signed in to the tailnet reach LAN addresses from anywhere. It needs no router port-forward.

The router depends on the cluster: while k3s is down or being rebuilt, there is no remote access.

## Setup

Do steps 1 to 3 before merging, so the Application is healthy on its first sync. Run step 3 from a checkout that
contains `platform/tailscale`: until the merge, `main` doesn't have its Vault resources. Admin console menu names may
differ.

1. **Tailnet policy** (<https://login.tailscale.com/admin/acls>). Terraform owns this from `terraform/tailscale`, so
   edit `policy.hujson` there, not the console; a console edit is reverted by the next apply. Define the tag and
   auto-approve the route:

   ```json
   "tagOwners": { "tag:k8s-router": ["autogroup:admin"] },
   "autoApprovers": { "routes": { "192.168.0.0/24": ["tag:k8s-router"] } }
   ```

   If you have replaced the default allow-all rule, also allow your users to reach `192.168.0.0/24`.
2. **OAuth client** (Settings, OAuth clients or Trust credentials). Grant only the auth keys write scope, with tag
   `tag:k8s-router`. The secret starts with `tskey-client-`. Unlike an auth key it does not expire, so it still works
   after a rebuild.
3. **Vault.** Create the policy, role and placeholder secret, then store the client secret. Keep the quotes and the
   two parameters: without them the router registers as ephemeral and waits for manual approval.

   ```bash
   scripts/apply-terraform.sh vault-config
   ```

   With `VAULT_ADDR` and `VAULT_TOKEN` set and Vault port-forwarded (README, Secret Management):

   ```bash
   read -rs TS_SECRET
   ```

   ```bash
   printf '%s?ephemeral=false&preauthorized=true' "$TS_SECRET" | vault kv put secret/tailscale/subnet-router authkey=-
   ```

   For rebuilds, add the same value to `secrets.yml` as `tailscale_auth_key`.
4. **Merge.** Check `kubectl -n tailscale get pods` shows the router Ready, and that the machine `webwizards-router`
   appears in the admin console with the subnet route approved.
5. **Clients.** Install Tailscale and sign in. On Linux, also run `sudo tailscale set --accept-routes` while away from
   home, and `sudo tailscale set --accept-routes=false` when you're back: an accepted route takes priority over the
   directly connected LAN, so LAN traffic would go through the router pod and fail while the cluster is down. Don't
   accept routes on a machine that stays on the home LAN.
6. **Split DNS** (managed by `terraform/tailscale`; do not edit it in the console). Queries for `webwizards-lab`,
   `home.arpa`, and `herbal`, `herbal-api`, `herbal-preview` (with every name under it) and `vault` in
   `webwizardssoftware.com` go to `192.168.0.214` (Blocky). The last four are LAN-only public names that must resolve to the Gateway. To apply
   it, see [terraform/tailscale/README.md](../terraform/tailscale/README.md).

## Check

From a device off the LAN, for example a phone hotspot:

- `http://grafana.webwizards-lab` loads.
- `ssh ww-user@webwizards-lab-2.home.arpa` connects.

`ping` through the router may fail even when TCP works, because it runs without raw-socket privileges.

## Limits

- **Same subnet at the remote site.** A network that also uses `192.168.0.0/24` overlaps with home. Depending on the
  client, either the local network or the tunnel wins (on Linux with accepted routes, the tunnel), so one of the two is
  unreachable. A phone hotspot on a different subnet avoids this.
- **Source addresses.** LAN hosts see VPN traffic as coming from the node running the router. The Gateway sees the
  router pod's address, so its LAN-only policies also allow the pod network (`10.42.0.0/16`). They cannot tell VPN
  users from other pods.
- **LAN-only traffic.** Only LAN traffic goes through the tunnel. There is no exit node.

## Re-registering

A cluster rebuild deletes the `tailscale-state` Secret, and the router registers as a new machine. Delete the old
machine in the admin console before rebuilding, so the new one gets the name `webwizards-router`. If it already
registered as `webwizards-router-1`, delete the old machine and rename the new one.
