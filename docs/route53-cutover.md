# Public DNS: Route53 cutover, registrar transfer and personal domain

`terraform/dns` is an external stack, like `terraform/vault-kms`: state in S3 (`docs/terraform-state.md`), AWS credentials, not run by `scripts/apply-terraform.sh` and unaffected by a cluster rebuild. Each step marked ⛔ is a live or paid action; run it only after an explicit go-ahead.

> **AWS account:** Run this DNS stack in the paid account `124393376418` using the `dns-paid` profile. Verify `aws sts get-caller-identity` before any apply; the Vault KMS stack stays in the free-tier account.

```bash
aws sts get-caller-identity                      # refresh with `aws login` if expired
export TF_VAR_home_ip="$(curl -fsS https://checkip.amazonaws.com)"
```

## 1. Export the IONOS zone and carry every record over

1. In the IONOS control panel (Domains & SSL → `webwizardssoftware.com` → DNS), export or copy **every** record. `dig` can't list a zone, so `primary_carried_records` in `terraform/dns/primary-records.tf` only holds what is visible publicly (MX, SPF, `_dmarc`, `autodiscover`). Look in particular for DKIM selectors, `google-site-verification` and other TXT records, SRV and CAA.
2. Add every missing record to `primary_carried_records` in `terraform/dns/primary-records.tf` and commit that change for review. Do not put zone data in a local-only file. Leave out the apex A, NS and SOA. Skip `argo`, `poke-db`, `*.poke-db` and `portfolio`: the stack declares them as CNAMEs to the apex. Merge values that share a name and type into one entry.
3. Mandatory before delegation: the full IONOS export is reviewed and committed. Until then `zone_export_complete` stays `false` and the `cutover_gate` check keeps warning.
4. Write the same names to a check file (one `name type` per line, `@` for the apex), e.g. `terraform/dns/ionos-records.txt`:

   ```
   @ MX
   @ TXT
   _dmarc CNAME
   autodiscover CNAME
   ```
5. Lower the TTLs at IONOS to the minimum (incl. NS if allowed) and wait for the old TTL to expire, so a mistake can be rolled back quickly.

Notes when adding records:
- Each element of `records` is a separate TXT record in the set. Several elements are right
  for distinct values at one name (e.g. SPF plus a verification TXT), but wrong for one DKIM key:
  that would publish several TXT records, none of them a valid key.
- A TXT character string holds at most 255 characters. Keep a long value (DKIM key) as exactly
  ONE list element and split it inside that HCL string with `\"\"`:
  `records = ["v=DKIM1; k=rsa; p=<first-chunk>\"\"<rest>"]`.
  Each segment (`v=DKIM1; k=rsa; p=<first-chunk>` and `<rest>`) must be ≤ 255 characters;
  the interior `\"\"` makes Route53 store two quoted character strings in one TXT record,
  which resolvers concatenate. Do not wrap the value in extra quotes: the provider adds the
  outer quotes itself.
- Merge values that share a name and type into one entry (the module rejects duplicates).

## 2. Create the zone and check it before the switch

```bash
terraform -chdir=terraform/dns init
terraform -chdir=terraform/dns plan
# Expect: 1 zone, the apex A, every record, 2 IAM users + 2 inline policies;
# no aws_route53domains_registered_domain, no personal zone; check "cutover_gate" warns.
terraform -chdir=terraform/dns apply              # ⛔ creates the (not yet delegated) zone
terraform -chdir=terraform/dns output -json primary_name_servers
```

Compare Route53 against IONOS for every carried record, and check the new hosts (`-I`: the apex is the value from `TF_VAR_home_ip`):

```bash
R53_NS=ns-XXX.awsdns-XX.com                       # one of the outputs
scripts/verify-dns-zone.sh -I -s "$R53_NS" -c ns1050.ui-dns.com -r terraform/dns/ionos-records.txt \
  webwizardssoftware.com:argo,poke-db,portfolio,pr-42.poke-db
dig @"$R53_NS" webwizardssoftware.com ANY +noall +answer   # eyeball the full set
```

Everything must be `ok`. Only then, in a reviewed commit, set `zone_export_complete = true` in `terraform/dns/variables.tf` (after the full export is in `primary-records.tf`) and re-plan: the `cutover_gate` warning disappears and nothing else changes.

## 3. Switch the nameservers at IONOS ⛔

IONOS → Domain → Nameservers → *Use custom nameservers*, enter the four Route53 nameservers. Then, as the old NS TTL expires (up to 48 h):

```bash
NS=$(terraform -chdir=terraform/dns output -json primary_name_servers | jq -r '.[]' | sed 's/^/-n /')
# shellcheck disable=SC2086
scripts/verify-dns-zone.sh $NS -r terraform/dns/ionos-records.txt webwizardssoftware.com:argo,poke-db,portfolio,pr-42.poke-db
```

Rollback: put the IONOS nameservers back; the IONOS zone is still intact.

## 4. Transfer the registration to Route53 Domains ⛔ (~$15, adds a year)

Only after section 3 has verified. IONOS blocks transfers within 60 days of registration or of a previous transfer.

1. At IONOS: disable the transfer lock and request the authorization code.
2. Check eligibility and price, then transfer with the Route53 nameservers so DNS never changes:

   ```bash
   aws route53domains check-domain-transferability --region us-east-1 --domain-name webwizardssoftware.com
   aws route53domains list-prices --region us-east-1 --tld com
   aws route53domains transfer-domain --region us-east-1 \
     --domain-name webwizardssoftware.com --duration-in-years 1 --auto-renew \
     --auth-code "$AUTH_CODE" \
     --nameservers $(terraform -chdir=terraform/dns output -json primary_name_servers | jq -r '.[] | "Name=\(.)"') \
     --admin-contact file://contact.json --registrant-contact file://contact.json --tech-contact file://contact.json \
     --privacy-protect-admin-contact --privacy-protect-registrant-contact --privacy-protect-tech-contact
   aws route53domains get-operation-detail --region us-east-1 --operation-id <id>   # until SUCCESSFUL (up to ~7 days)
   ```

   `contact.json` is the `ContactDetail` structure (`FirstName`, `LastName`, `ContactType: PERSON`, `Email`, `PhoneNumber: +1.5555555555`, address fields). Keep it out of Git. Approve the confirmation e-mail.
3. When the operation succeeds, re-run `scripts/verify-dns-zone.sh` (IONOS may reset nameservers during a transfer), then set `manage_registration = true` in a reviewed change, plan and apply ⛔. The plan should only show `aws_route53domains_registered_domain.primary` with `auto_renew = true` and the same four nameservers; destroying it later only removes it from state.

Registrar defaults to be aware of: `aws_route53domains_registered_domain` defaults to `transfer_lock = true`, and privacy protection on for the admin, registrant and tech contacts. The first registrar apply may therefore show those attributes changing; review the plan before applying.

## 5. Register the personal domain ⛔ (paid; `.me` costs more than `.com`)

```bash
aws route53domains check-domain-availability --region us-east-1 --domain-name jacoblpotter.me
# Optional: list-prices is not available on the AWS free tier; check the .me price on the AWS pricing page instead.
# aws route53domains list-prices --region us-east-1 --tld me
aws route53domains register-domain --region us-east-1 --domain-name jacoblpotter.me --duration-in-years 1 --auto-renew \
  --admin-contact file://contact.json --registrant-contact file://contact.json --tech-contact file://contact.json \
  --privacy-protect-admin-contact --privacy-protect-registrant-contact --privacy-protect-tech-contact
aws route53domains get-operation-detail --region us-east-1 --operation-id <id>   # until SUCCESSFUL
```

If the name is taken, pick the closest available one and set `personal_domain` (and the chart placeholders) to it. Registration creates a hosted zone; **adopt it, never create a second one**:

```bash
aws route53 list-hosted-zones-by-name --dns-name jacoblpotter.me --query 'HostedZones[].[Id,Name,Config.Comment]'
# Expect exactly one zone. Set personal_domain_zone_id = "Z..." (without /hostedzone/), then:
terraform -chdir=terraform/dns plan
# Expect: module.personal[0].aws_route53_zone.this "will be imported" (no zone create), plus the apex A,
# the www CNAME and in-place policy updates adding the new zone.
terraform -chdir=terraform/dns apply              # ⛔
```

Then set `manage_personal_registration = true`, plan (only the registered-domain resource, nameservers unchanged) and apply ⛔. Check: `scripts/verify-dns-zone.sh webwizardssoftware.com:argo jacoblpotter.me:www`.

## 6. Access keys for cert-manager and DDNS

Terraform has no `aws_iam_access_key`, so keys never reach state. Create them yourself and hand them to `terraform/vault-config` (seed-once, write-only):

```bash
aws iam create-access-key --user-name cert-manager-dns --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
aws iam create-access-key --user-name ddns-updater     --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
```

Seed them on the next `vault-config` apply (`scripts/apply-terraform.sh vault-config`, or `ansible/rebuild.yml`). They are used only when the secret does not exist yet:

```bash
export TF_VAR_cert_manager_route53_access_key_id=AKIA... TF_VAR_cert_manager_route53_secret_access_key=...
export TF_VAR_ddns_route53_access_key_id=AKIA...         TF_VAR_ddns_route53_secret_access_key=...
scripts/apply-terraform.sh vault-config            # ⛔ apply
```

Without these variables, `REPLACE_ME` placeholders are seeded, and DNS-01 challenges and DDNS runs fail with an auth error (`InvalidClientTokenId`). If the placeholders are already seeded, write the real keys into Vault yourself: `vault kv put secret/dns/ddns access-key-id=AKIA... secret-access-key=...` (likewise `secret/cert-manager/route53`). VSO resyncs Secret `ddns-route53` (namespace `dns`) and `route53-credentials` (namespace `cert-manager`).

Store both in your password manager. To rotate: create a second key, write it into Vault at `cert-manager/route53` and `dns/ddns` (`access-key-id`, `secret-access-key`), then `aws iam delete-access-key` the old one. The seed-once secrets in `terraform/modules/vault/secrets.tf` do not overwrite existing values, so rotation is a manual Vault write.

## 7. DDNS CronJob and DuckDNS retirement

**DDNS ships disabled (`ddns.enabled: false` in `platform/dns/values.yaml`)**, so merging renders no CronJob and no DDNS Vault resources. Enable it in a reviewed commit (`ddns.enabled: true`) only after `terraform/dns` is applied (§2) and the real `ddns-updater` keys are in Vault (§6); before that every run would fail. `ddns.awsRegion` (default `us-east-2`, the same as `terraform/dns`) sets the CLI region; Route53 itself is global.

Once enabled, `platform/dns` runs CronJob `ddns-updater` every 5 minutes (`templates/ddns.yaml`, script `files/ddns.sh`, pinned `amazon/aws-cli` image). It reads the IP from `https://checkip.amazonaws.com`, refuses anything that is not a public IPv4 address, and UPSERTs the apex A only when it differs. A missing, multi-value or alias apex A record is not an error: the job falls back to `ddns.ttl` and UPSERTs a plain A record with the current IP. Only apexes listed in `ddns.records` in `platform/dns/values.yaml` are touched, and the `ddns-updater` IAM policy only allows UPSERT of those A records. After adopting the personal zone (section 5), uncomment its entry in `ddns.records` (it must match `terraform -chdir=terraform/dns output ddns_records`).

Verify once DDNS is enabled and synced (`kubectl create job` is a live write ⛔):

```bash
kubectl -n dns get secret ddns-route53                                   # synced by VSO
kubectl -n dns create job --from=cronjob/ddns-updater ddns-manual-1
kubectl -n dns logs job/ddns-manual-1     # "<apex>: unchanged (<ip>)" or "updated <old> -> <ip>"
kubectl -n dns delete job ddns-manual-1
scripts/verify-dns-zone.sh webwizardssoftware.com:argo   # without -I: apex == public IP
```

Optional deny check with the DDNS keys (must fail with `AccessDenied`):

```bash
aws route53 change-resource-record-sets --hosted-zone-id <zone-id> --change-batch \
  '{"Changes":[{"Action":"UPSERT","ResourceRecordSet":{"Name":"argo.webwizardssoftware.com.","Type":"TXT","TTL":60,"ResourceRecords":[{"Value":"\"x\""}]}}]}'
```

If the job fails while the IP changes, every host is down. Check `kubectl -n dns get jobs`, and upsert the apex by hand with the CLI if needed.

Retire DuckDNS once the CronJob has kept the apex on the home IP for a few days (`verify-dns-zone.sh` passes without `-I`, and `dig +short argo.webwizardssoftware.com @1.1.1.1` shows the apex chain, not `devopswiz.duckdns.org`):

1. Stop and remove the DuckDNS updater wherever it runs (router, cron or container outside this repo; nothing in this repo runs it).
2. Delete the `devopswiz` subdomain in the DuckDNS account, or leave it to expire. Nothing points at it any more.

## 8. cert-manager and the Let's Encrypt ClusterIssuers

`platform/cert-manager` (bootstrap wave -1, after the Vault Secrets Operator at -2; server-side apply) installs cert-manager v1.21.3 with its CRDs and the ClusterIssuers `letsencrypt-staging` and `letsencrypt-prod`. Both use the `route53` DNS-01 solver (`clusterIssuers.route53.region: us-east-2`) with the `cert-manager-dns` keys from Secret `route53-credentials` (namespace `cert-manager`, synced by VSO from `cert-manager/route53`). `cnameStrategy: None` keeps the TXT record at `_acme-challenge.<name>`, the only name the IAM policy allows. The propagation check queries only 1.1.1.1 and 8.8.8.8, so Blocky's LAN answers don't interfere.

Read-only checks after Argo CD syncs:

```bash
kubectl -n cert-manager get pods
kubectl -n cert-manager get vaultstaticsecret route53-credentials -o jsonpath='{.status}'; echo
kubectl get clusterissuer letsencrypt-staging letsencrypt-prod   # READY True
```

A ClusterIssuer is `Ready` once its ACME account is registered, which doesn't use the Route53 keys. A key that is still `REPLACE_ME` shows up only when a Challenge runs (`kubectl get challenges -A`, `kubectl describe challenge ...`: `InvalidClientTokenId`); fix it as in §6. Issue certificates from `letsencrypt-staging` first and switch to `letsencrypt-prod` once staging works (prod allows 5 duplicate certificates per week).

## 9. Wildcard certificate `webwizardssoftware-tls`

`platform/gateway` owns Certificate `webwizardssoftware-tls` (namespace `default`, `templates/certificate.yaml`). cert-manager writes the issued key pair into the Secret of the same name, which the Gateway's HTTPS listener references. Names come from `certificate.dnsNames` in `platform/gateway/values.yaml`: `webwizardssoftware.com`, `*.webwizardssoftware.com`, `*.poke-db.webwizardssoftware.com` and `*.herbal-preview.webwizardssoftware.com` (the PR previews; a wildcard matches one label only), `jacoblpotter.me` and `*.jacoblpotter.me`. `renewBefore: 720h` renews 30 days before expiry.

**The Certificate ships disabled (`certificate.enabled: false`).** The gateway Application auto-syncs (`prune`, `selfHeal`), so merging `enabled: true` starts ACME orders at once. Each name is validated at `_acme-challenge.<name without *.>` in its own zone, and an order is all-or-nothing: until both zones are in Route53 and delegated, every order fails. Once a staging order succeeds, cert-manager replaces the trusted certificate in the Secret with an untrusted staging one. While the Certificate is disabled, nothing changes: the hand-supplied Sectigo wildcard in the Secret keeps serving (`*.webwizardssoftware.com` only), previews stay on HTTP (`routes.lan` override in `apps/poke-db/values-preview.yaml`), and the hosts in `certificate.httpsRedirectHosts` are not redirected.

### Back up and restore the Secret

A plain `-o yaml` dump keeps `resourceVersion`, `uid` and `managedFields`. Restoring it fails, either on create ("resourceVersion should not be set") or with a Conflict on an existing Secret. Back up without server metadata:

```bash
umask 077
kubectl -n default get secret webwizardssoftware-tls -o json \
  | jq 'del(.metadata.resourceVersion, .metadata.uid, .metadata.creationTimestamp,
            .metadata.managedFields, .metadata.ownerReferences, .metadata.generation,
            .metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])' \
  > ~/webwizardssoftware-tls.$(date +%F).json          # keep out of Git (contains the private key)
jq -r '.data["tls.crt"]' ~/webwizardssoftware-tls.*.json | base64 -d | openssl x509 -noout -issuer -enddate -ext subjectAltName
```

Restore (⛔ live write). This works both when the Secret exists (it takes over `data` from cert-manager's field manager) and after a rebuild, when it doesn't:

```bash
kubectl apply --server-side --force-conflicts --field-manager=tls-restore -f ~/webwizardssoftware-tls.<date>.json
```

**Restoring a non-cert-manager certificate (the Sectigo backup) only works after the Certificate is gone.** Otherwise cert-manager sees a Secret that doesn't match the Certificate and reissues right away. Do it in this order:

1. Set `certificate.enabled: false` in a reviewed commit. In the same commit, restore the `routes.lan` override in `apps/poke-db/values-preview.yaml` and in `apps/portfolio/values.yaml` replace the `jacoblpotter.me` host with `portfolio.webwizardssoftware.com` (its `portfolio` CNAME stays in `terraform/dns`) and empty `hostRedirects`; add `portfolio.webwizardssoftware.com` back to `httpsRedirectHosts` in `platform/gateway/values.yaml`. `scripts/validate-charts.sh` (CI) fails if these three disagree.
2. Wait until Argo CD has synced and pruned it: `kubectl -n default get certificate webwizardssoftware-tls` must return `NotFound`. The Secret stays, because cert-manager doesn't set owner references by default.
3. Restore the backup as above. Optionally drop the leftover cert-manager metadata: `kubectl -n default annotate secret webwizardssoftware-tls cert-manager.io/certificate-name- cert-manager.io/issuer-name- cert-manager.io/issuer-kind- cert-manager.io/issuer-group- cert-manager.io/common-name- cert-manager.io/alt-names- cert-manager.io/ip-sans- cert-manager.io/uri-sans-` and `kubectl -n default label secret webwizardssoftware-tls controller.cert-manager.io/fao-`.
4. Check with `scripts/verify-tls.sh argo.webwizardssoftware.com` (the issuer check fails for Sectigo; SANs, expiry and chain must pass).

A backup of a cert-manager-issued certificate keeps its `cert-manager.io/*` annotations. Restored before or after the gateway syncs, cert-manager adopts it while it is valid and matches the Certificate (same names and issuer), instead of reissuing.

### Enable: staging, then prod ⛔

Prerequisites: the primary zone is cut over (§3), the personal domain is registered and its zone adopted and delegated (§5), the Route53 keys are real in Vault (§6, no `REPLACE_ME`), both ClusterIssuers are `Ready` (§8), and the current Secret is backed up (above). Check delegation with `dig +short NS jacoblpotter.me @1.1.1.1` and `dig +short NS webwizardssoftware.com @8.8.8.8`; both must return the Route53 nameservers.

1. **Staging.** In one reviewed commit:
   - set `certificate.enabled: true` (keep `certificate.issuer: letsencrypt-staging`) in `platform/gateway/values.yaml`;
   - remove the `routes:` block from `apps/poke-db/values-preview.yaml`. An exact preview host on the HTTP listener would win over the `*.poke-db` redirect, so previews would never be redirected to HTTPS;
   - set `routes.public.hosts` to `jacoblpotter.me` and restore the `www.jacoblpotter.me` → `jacoblpotter.me` entry in `hostRedirects` in `apps/portfolio/values.yaml`, and remove `portfolio.webwizardssoftware.com` from `httpsRedirectHosts` in `platform/gateway/values.yaml`;
   - remove the static TLS Secret from Ansible: the `Create {{ tls_secret_name }}` task and its warning in `ansible/rebuild.yml`, `tls_secret_name`/`tls_secret_namespace` in `ansible/inventory/group_vars/all/main.yml`, and the PEM placeholders in `secrets.example.yml` (drop the PEMs from your encrypted `secrets.yml` too). Otherwise a rebuild would overwrite the issued certificate with the old one.

   The TLS cutover pairing check in `scripts/validate-charts.sh` fails CI unless the gateway Certificate, the preview `frontend-lan` route without the public host and the portfolio `jacoblpotter.me` hosts all land together.

   After the sync, watch `kubectl get certificaterequests,orders,challenges -A`. Once the certificate is `Ready`, **every public host shows an untrusted-issuer warning** until step 2. To abort, roll back as described in "Back up and restore the Secret".
2. **Prod.** When `kubectl -n default get certificate webwizardssoftware-tls` is `READY True` and `scripts/verify-tls.sh -s` passes (SANs and expiry), set `certificate.issuer: letsencrypt-prod` in a reviewed commit. cert-manager reissues because the issuer changed.
3. **Verify** with `scripts/verify-tls.sh` (default hosts: the apex, `argo`, `pr-42.poke-db` and `jacoblpotter.me`; add `-c 192.168.0.215` to test from the LAN). Every check must pass: the Let's Encrypt issuer, the SAN, more than 30 days to expiry and a verified chain. Then back up the prod Secret.

Once the certificate is enabled:

- HTTP → HTTPS (301) for `httpsRedirectHosts` plus `certificate.httpsRedirectHosts` (`*.poke-db.webwizardssoftware.com`, `jacoblpotter.me`, `www.jacoblpotter.me`). LAN hosts (`*.webwizards-lab`) stay on HTTP.
- The portfolio answers only on `jacoblpotter.me`; `www.jacoblpotter.me` returns a 301 to the apex with the path kept (`hostRedirects` in `apps/portfolio/values.yaml`). `portfolio.webwizardssoftware.com` is no longer routed. Keep the personal domain the same in the gateway values, the portfolio values and `personal_domain`.

Read-only checks:

```bash
kubectl -n default get certificate webwizardssoftware-tls            # READY True
kubectl -n default describe certificate webwizardssoftware-tls       # events, renewal time
kubectl get certificaterequests,orders,challenges -A                 # while issuing
scripts/verify-tls.sh -s                                             # staging: issuer "(STAGING) Let's Encrypt"
```

### Rate limits and rebuilds

Since the staging commit, `ansible/rebuild.yml` no longer creates a static TLS Secret: after a rebuild, HTTPS is available once cert-manager issues (or you restore) `webwizardssoftware-tls`.

After the cutover, Let's Encrypt prod allows 5 certificates per week for the same set of names, and 50 per registered domain per week. Every rebuild starts with an empty cluster and would issue a new certificate. Before an intentional rebuild, back up the issued Secret (above). Afterwards, restore it with the server-side apply command as soon as the cluster is up, ideally before the gateway Application syncs. cert-manager then adopts it instead of reissuing.

After a rebuild without a backup, HTTPS stays down until Vault is unsealed, `vault-config` has seeded the Route53 keys and the certificate is issued. If the limit is hit, switch `certificate.issuer` back to `letsencrypt-staging` (browsers will warn) or restore an older backup, and wait out the period shown in the order's error.
