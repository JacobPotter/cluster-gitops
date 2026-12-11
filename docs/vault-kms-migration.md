# Vault AWS KMS Auto-Unseal: Staged Migration Runbook

This runbook describes the migration of the existing single-node Vault 1.17.2
from Shamir sealing to AWS KMS in `us-east-2`. This document does not authorize
applying Terraform or restarting Vault.

> **Fresh rebuild:** the Vault chart (`platform/vault`) now ships with the
> `awskms` seal enabled by default. On a freshly rebuilt cluster there is no
> Shamir data to migrate: provision the KMS key, create the
> `vault-kms-credentials` Secret, sync the `vault` Application, initialize
> Vault with recovery keys, and apply `terraform/vault-config`. `ansible/rebuild.yml`
> performs all of these steps. The seal
> migration sections below apply only to an existing Shamir-sealed Vault
> whose data must be preserved.

## Staged configuration

- `terraform/vault-kms/` is a separate Terraform root. It creates a customer-
  managed KMS key and alias `alias/vault-auto-unseal`, and imports the existing
  `vault-kms-access` inline policy before restricting it to that key. Terraform
  credentials are supplied by the operator's AWS CLI environment/profile, not
  by Terraform variables or files in the repository. Use
  `AWS_PROFILE=terraform-process`: the AWS provider can't read `aws login`
  sessions (see `docs/terraform-state.md`, "AWS credentials").
- `platform/vault/` is an umbrella Helm chart over `hashicorp/vault` 0.28.1.
  Its `values.yaml` retains the chart's listener and `/vault/data` file
  storage settings and adds the `awskms` seal block. The `vault` Application
  in `bootstrap/values.yaml` is not auto-synced.
- The Vault pod expects a pre-created Kubernetes Secret named
  `vault-kms-credentials` in namespace `vault`, containing keys
  `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. The Secret is not created or
  committed by this repository.

## Prerequisites and safeguards

Before proceeding, verify all of the following:

1. Vault is initialized, unsealed, and still reports `Seal Type shamir` on
   version 1.17.2. Confirm the current PVC and standalone file-storage setup.
   If Vault is sealed, unhealthy, or has changed versions, stop and reassess.
2. The existing Shamir key is accessible and securely stored outside the
   cluster. Do not copy it into this repository or share it in logs or chat.
3. A backup of `/vault/data` has been restored to an isolated, disposable Vault
   1.17.2 instance and verified as initialized, sealed, and unsealed with the
   existing Shamir key. A tar archive copied while Vault is actively writing
   file storage may be inconsistent; do not treat an unverified online archive
   as a recovery backup. Take a consistent backup with Vault quiesced and retain
   it outside the cluster and repository.
4. The outage window, operator access, recovery procedure, and dependent-service
   checks are agreed in advance. This is a single-node deployment; expect Vault
   and VSO-backed workloads to be unavailable during the seal migration.
5. The AWS account and `us-east-2` region are confirmed. Review the KMS key's
   monthly charge and protect the key against disabling or deletion. The key
   must remain available for Vault to unseal; Shamir recovery keys cannot
   replace an unavailable or deleted KMS key.

## Provision and review AWS resources

Use the independent root, not `terraform/modules/vault`:

```shell
terraform -chdir=terraform/vault-kms fmt -check
terraform -chdir=terraform/vault-kms init
terraform -chdir=terraform/vault-kms validate
terraform -chdir=terraform/vault-kms plan
```

The first plan should show an import of the existing
`vault-kms-unseal:vault-kms-access` policy and an in-place policy restriction to
the new KMS key, plus creation of the key and alias. Review the import and every
planned action before any apply. Do not create a second IAM user, overwrite the
existing policy outside Terraform, or run apply as part of this staging task.
Protect the state and any saved plan; never pass AWS credentials as Terraform
variables or commit them.

The IAM policy grants only the KMS operations used by Vault and scopes them to
the new key ARN. `prevent_destroy` and the 30-day deletion window are safeguards,
not protection against an administrator disabling or scheduling deletion of
the key in AWS. Keep key administration separate from the Vault runtime IAM
user.

## Deliver AWS credentials to Kubernetes

Create the Kubernetes Secret out of band only after the IAM policy has been
reviewed and the access key is securely stored. Use a protected local env file
or an approved secret-management workflow; do not place credentials in a
manifest, shell command arguments, Terraform state, Git, or chat. Restrict
Secret read access to cluster administrators and ensure Kubernetes Secret data
is protected at rest according to the cluster's security configuration.

The expected Secret name, namespace, and key names are referenced by
`platform/vault/values.yaml`. Updating environment-backed credentials does not necessarily change an
already running container's environment; rotate keys using a planned pod
rollout, and verify the replacement key before retiring an old key.

## Review the KMS configuration

Before syncing, render the chart and inspect the Vault ConfigMap, Secret
references, region, and KMS alias:

```shell
helm dependency build platform/vault
helm template vault platform/vault -n vault
```

Confirm the alias exists in `us-east-2` and resolves to the Terraform-managed
key. The `vault` Application is synced by hand, so nothing changes in the
cluster until an operator syncs it during the approved window. The values'
`standalone.config` replaces the chart's default HCL, so preserve the listener
and file-storage stanzas.

## Shamir-to-KMS migration

Follow HashiCorp's [seal migration procedure](https://developer.hashicorp.com/vault/docs/concepts/seal)
for the exact Vault version. In summary, take the Vault server offline, update
the seal configuration, bring the single server back up, and complete migration
with `vault operator unseal -migrate` using the existing Shamir key threshold.
Every unseal command in the migration must include `-migrate`. Do not run
`vault operator init`; this is an existing Vault with data to preserve.

The migration requires the old Shamir material and the new KMS service to be
available. Treat migration as a one-way operational event until the documented
reverse migration is tested and approved. Simply reverting Helm values does
not restore the old seal. HashiCorp documents migration back to Shamir as a
separate procedure using `disabled = true` on the auto-seal stanza and the
recovery-key threshold; use that version-specific procedure rather than
improvising a rollback.

After migration, securely store the generated recovery material. Recovery keys
authorize recovery operations but cannot unseal Vault if AWS KMS is unavailable.
Retain the verified pre-migration backup until post-migration validation is
complete.

## Post-migration verification and recovery

During the approved window, verify without exposing secret values:

- `vault status` reports initialized, unsealed, and AWS KMS seal type.
- Vault logs show successful KMS access and no seal or storage errors.
- Existing secrets and authentication integrations remain available, including
  VSO synchronization and dependent workloads.
- A controlled restart is performed only after migration is confirmed and the
  recovery materials and AWS access are ready; verify auto-unseal afterward.
- The KMS key remains enabled and protected from deletion, and the pod can use
  the expected credential Secret.

If the migration or verification fails, stop further changes. Preserve logs
without tokens or secret values, keep the backup and all recovery material, and
follow the approved Vault-version-specific recovery procedure. Do not reinitialize
Vault or delete its PVC.

## References

- [Vault AWS KMS seal configuration](https://developer.hashicorp.com/vault/docs/configuration/seal/awskms)
- [Vault seal and migration concepts](https://developer.hashicorp.com/vault/docs/concepts/seal)
- [AWS KMS pricing](https://aws.amazon.com/kms/pricing/)
