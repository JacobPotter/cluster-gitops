# Vault AWS KMS Auto-Unseal: Staged Migration Runbook

This runbook describes the migration of the existing single-node Vault 1.17.2
from Shamir sealing to AWS KMS in `us-east-2`. The KMS Terraform root and
Kustomize overlay are staged only; this document does not authorize applying
Terraform, activating the overlay, or restarting Vault. Keep Vault on Shamir
until every prerequisite below is verified and an outage window is approved.

## Staged configuration

- `terraform/vault-kms/` is a separate Terraform root. It creates a customer-
  managed KMS key and alias `alias/vault-auto-unseal`, and imports the existing
  `vault-kms-access` inline policy before restricting it to that key. Terraform
  credentials are supplied by the operator's AWS CLI environment/profile, not
  by Terraform variables or files in the repository.
- `bootstrap/overlays/vault-kms/` is an opt-in overlay for the existing Argo CD
  Vault Application. It retains the chart's listener and `/vault/data` file
  storage settings and adds the `awskms` seal block. The base bootstrap target
  does not include this overlay. The overlay contains a local copy of the base
  Application because Kustomize forbids loading a resource from above its root;
  keep its chart version and Application metadata aligned with
  `bootstrap/vault.yaml`.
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

The expected Secret name, namespace, and key names are referenced by the opt-in
overlay. Updating environment-backed credentials does not necessarily change an
already running container's environment; rotate keys using a planned pod
rollout, and verify the replacement key before retiring an old key.

## Review and activate the overlay

Before activation, render `bootstrap/overlays/vault-kms/` and inspect the
resulting Argo CD Application, embedded Helm values, Secret references, region,
and KMS alias. Confirm the alias exists in `us-east-2` and resolves to the
Terraform-managed key. Do not edit the active `bootstrap/kustomization.yaml`
until the prerequisites and outage window are approved.

During the window, make the explicit GitOps switch by replacing the base Vault
resource with `overlays/vault-kms` in the active bootstrap Kustomize target; do
not include both the base Application and overlay, which would define the same
Argo CD Application twice. Review the rendered result again before allowing
Argo CD to sync. The overlay's configuration replaces the chart's standalone
HCL, so preserve the listener and file-storage stanzas shown in the overlay.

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
