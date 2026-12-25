# Cluster nodes (Ansible)

These playbooks manage the k3s nodes. Everything after Argo CD (MetalLB, Envoy Gateway, Vault, VSO, platform, apps) is
reconciled from Git by `bootstrap/`.

| Playbook | Destructive | Use it to |
|---|---|---|
| `join-agent.yml` | No | Add agents to the running cluster, and keep the existing nodes' host config, firewall, k3s config and labels in sync. Safe to re-run. |
| `rebuild.yml` | **Yes** (`k3s` tag) | Wipe every node and build a fresh cluster (one server, the rest agents), then bootstrap Argo CD and Vault. |
| `users.yml` | No | Make `ww-user` a key-only admin on every node: create it if missing, authorize the SSH keys, passwordless sudo, locked password, key-only SSH. Run it once with `-K` on each new host. Safe to re-run. |
| `libvirt-host.yml` | No | Make the `libvirt_hosts` KVM hypervisors (QEMU + libvirt, headless) for Virt-Manager on the Mac. Safe to re-run. See [VMs on webwizards-lab-2](#vms-on-webwizards-lab-2). |

## Nodes

| Host | Group | IP | Kubernetes node name | Notes |
|---|---|---|---|---|
| `webwizards-lab-1` | `k3s_server` | `192.168.0.213` | `potter-dev-lab` | Ollama (GPU) on the host; holds the stateful volumes |
| `webwizards-lab-2` | `k3s_agent` | `192.168.0.49` (static) | `webwizards-lab-2` | i7 10th gen, 64 GB, NVMe. KVM host (`libvirt_hosts`). Preferred cluster-init server once the cluster moves to etcd (#130/#131) |

- `inventory/hosts.yml` defines the groups: `k3s_server` (exactly one, SQLite), `k3s_agent`, and `k3s_cluster` (both); `libvirt_hosts` lists the KVM hosts (`libvirt-host.yml`).
- `inventory/host_vars/<host>/main.yml` holds each node's settings:
  - `node_ip` and `node_hostname`
  - optional `node_static_network` (netplan by default; `manager: networkmanager` plus `connection:` edits an
    existing NetworkManager profile instead) and `root_lv` (grow the root LV)
  - optional `extra_disks` (blank disks formatted ext4 on first run and mounted, for example `/mnt/hdd`; a disk with partitions is refused). `mount-disks.yml` applies only
    this, without the rest of node setup
  - `k3s_node_labels` (placement, see `docs/node-placement.md`)
  - `k3s_node_name`, only when it differs from the host name
  - `kubelet_system_reserved_memory` (optional): kubelet `systemReserved` memory, written as a drop-in by
    `install-k3s.yml` and `libvirt-host.yml` (`tasks/kubelet-system-reserved.yml`)
  - `libvirt_images_lv` (KVM hosts): the LV mounted at `/var/lib/libvirt/images`
- `inventory/group_vars/all/main.yml` holds the versions (`k3s_version`, `argocd_version`), the server flags (`k3s_config`), the kubelet image GC settings (`kubelet_image_gc`, written to every node as a kubelet config drop-in), and the networks.

**Node name vs host name.** `webwizards-lab-1` was called `potter-dev-lab`. Every existing local-path PV is bound to
`kubernetes.io/hostname=potter-dev-lab`, so the host keeps `k3s_node_name: potter-dev-lab` while its OS hostname is
`webwizards-lab-1`. `install-k3s.yml` refuses any change to a running node's name, and `prepare-node.yml` refuses to
change a hostname until `node-name` is pinned in the k3s config. A full rebuild ignores the override and registers
every node under its host name. After a rebuild, delete `k3s_node_name` from the host vars, or `join-agent.yml` fails.

## What runs on every node

Shared task files in `tasks/`, used by both playbooks:

- **`prepare-node.yml`**: hostname and `/etc/hosts`; static address and DNS when `node_static_network` is set (netplan: the old
  files move to `/root/*.disabled`; NetworkManager: the named connection is edited in place and re-activated; either
  way Ansible reconnects on `node_ip`); root LV growth; `overlay`/`br_netfilter` and
  forwarding sysctls; `fs.inotify.max_user_instances=512` (the default of 128 runs out, and pods fail to start with "too many open files"); `kernel.apparmor_restrict_unprivileged_unconfined=0` in `/etc/sysctl.d/20-apparmor.conf`, so containers get the plain `cri-containerd.apparmor.d` profile instead of a stack that denies signals inside the container (#117); journald capped at `journald_max_use` (#118); AppArmor audit lines kept out of the rsyslog files (#117); kdump removed (`kdump-tools`, `kexec-tools`, `makedumpfile` purged, GRUB regenerated; the crashkernel memory returns at the next reboot); on nodes with Docker, a daily `docker-prune.timer` (unused images and build cache older than `docker_prune_until`, build cache capped at `docker_build_cache_max`; containers and volumes untouched); `postgres_storage_path`; an NTP sync check.
- **`firewall.yml`**: only **adds** ufw allow rules, and never enables, disables, resets or changes default policies:
  - SSH from the LAN
  - everything from the other k3s nodes (API, kubelet, flannel VXLAN, MetalLB memberlist, node-exporter, etcd later)
  - pod and Service CIDRs, plus routed traffic to and from pods, so MetalLB VIP traffic crosses FORWARD
  - 6443/tcp from the LAN on servers
- **`install-k3s.yml`**: writes `/etc/rancher/k3s/config.yaml`:
  - server: `k3s_config`
  - agent: `server`, the join token read from the server, `node-ip`
  - both: `node-name` and `node-label`

  It then installs `k3s_version` if k3s is missing, restarts k3s if the config changed, waits for the node to be Ready, and applies the labels.

## Prerequisites (this machine)

- `ansible-core` (`uv tool install ansible-core` or `brew install ansible`), `kubectl`, `jq`, `curl`, Terraform 1.11+ (`brew install hashicorp/tap/terraform`)
- Collections: `ansible-galaxy collection install -r requirements.yml`
- SSH to every node as `ww-user` with your default key (`~/.ssh/id_ed25519`), with passwordless sudo from `users.yml` (a new host needs one `users.yml -K` run first)
- The KMS key exists (`terraform -chdir=terraform/vault-kms apply`, one time)

## Secrets

```bash
cd ansible/inventory/group_vars/all
cp secrets.example.yml secrets.yml     # git-ignored
$EDITOR secrets.yml                    # KMS access key required; admin user hash for users.yml; seed values optional
ansible-vault encrypt secrets.yml
```

Keep the vault password (and a copy of `secrets.yml`) in your password manager. Every playbook needs the vault password,
because the inventory loads `secrets.yml`: pass `--ask-vault-pass`, or read it from 1Password.

### Vault password from 1Password (`op`)

`scripts/ansible-vault-pass` prints the password with `op read`. Set it once per shell, and drop `--ask-vault-pass` from
every command (`ansible-playbook` and `ansible-vault`):

```bash
export ANSIBLE_VAULT_PASSWORD_FILE="$(git rev-parse --show-toplevel)/scripts/ansible-vault-pass"
export ANSIBLE_VAULT_OP_REF='op://<vault>/<item>/password'   # field menu -> Copy Secret Reference
```

Or pass it to one command: `--vault-password-file ../scripts/ansible-vault-pass`. Without `ANSIBLE_VAULT_OP_REF`, the
script reads `op://cluster/ansible-vault/password`. It isn't set in `ansible.cfg`, because Ansible runs
the password file at startup, even for `--syntax-check`, which would break CI and machines without `op`.

## Add a fresh server as an agent

1. Install Ubuntu Server with the user `ww-user` (same password as the other nodes) and OpenSSH, with your key.
   Install it on NVMe, and don't let `/` stay small: set `root_lv` if the installer leaves the volume group mostly free.
2. Reserve its IP on the router (README, router runbook), and add a Blocky record in `platform/dns/values.yaml`.
3. Add the host to `k3s_agent` in `inventory/hosts.yml`, and create `inventory/host_vars/<host>/main.yml` with `node_ip`,
   `node_hostname` and `node_static_network`.
4. Review, then join. On the first run, pass the address it has now (for example from DHCP), keyed by the host's
   `node_hostname`:
   ```bash
   cd ansible
   ansible-playbook join-agent.yml --ask-vault-pass --check --diff \
     -e '{"node_bootstrap_ips": {"<host>": "<current-ip>"}}'
   ansible-playbook join-agent.yml --ask-vault-pass \
     -e '{"node_bootstrap_ips": {"<host>": "<current-ip>"}}'
   ```
   `--check` stops short of the netplan change and the install, so it can't show the later steps' diffs.
5. Check `kubectl get nodes -o wide --show-labels`, and run `scripts/verify-lan-dns.sh`.

`join-agent.yml` also updates the server first. When the server's k3s config changes (for example new labels), k3s
restarts once: the API is unavailable for a few seconds, and workloads keep running.

## Admin user: key-only, passwordless sudo

`users.yml` makes `ww-user` the same key-only admin on every node:

- creates it if missing (a host installed with another user; `webwizards-lab-1` was installed with `jlp5353`, which is
  left untouched)
- authorizes `admin_user_ssh_public_keys` (`inventory/group_vars/all/main.yml`); other keys stay
- `/etc/sudoers.d/90-ww-user`: `ww-user ALL=(ALL:ALL) NOPASSWD: ALL`, checked with `visudo`
- locks the password (`usermod -L`), so no password logs in as `ww-user` anywhere
- `/etc/ssh/sshd_config.d/00-key-only.conf`: `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, checked with
  `sshd -t` before sshd reloads

Every key authorized for `ww-user` is a root credential on the node, and there is no password to fall back on. Keep a
backup key that does not live on this machine in `admin_user_ssh_public_keys`. If SSH fails completely, use the
node's console: GRUB → Advanced options → recovery mode → root shell.

Run it once on each host, with the sudo password (`-K`) for the last time:

```bash
ansible-playbook users.yml -K --ask-vault-pass                                            # hosts that have ww-user
ansible-playbook users.yml -l webwizards-lab-1 -e ansible_user=jlp5353 -K --ask-vault-pass  # host installed with another user
```

After that no playbook needs `-K`. To revert, give `ww-user` a password on each node that never had one
(`sudo passwd ww-user`), set `admin_user_passwordless_sudo: false` and re-run.

## VMs on webwizards-lab-2

`webwizards-lab-2` runs QEMU/KVM + libvirt next to k3s. It's headless: Virt-Manager runs on the Mac and connects over
SSH as `ww-user`, the same key Ansible uses.

```bash
ansible-playbook libvirt-host.yml --check --diff
ansible-playbook libvirt-host.yml
```

`libvirt-host.yml` (`tasks/libvirt.yml`):

- creates `libvirt_images_lv` (60G, `ubuntu-vg/libvirt-images`), ext4, mounted at `/var/lib/libvirt/images`, so VM disks
  can't fill `/`. To grow it, raise `size` and re-run; it never shrinks
- installs `qemu-system-x86`, `libvirt-daemon-system`, `ovmf` (UEFI), `swtpm` (TPM) and enables libvirt
- adds `ww-user` to `libvirt` and `kvm`, so `qemu:///system` needs no sudo
- defines, autostarts and starts the `default` NAT network (`virbr0`, `192.168.122.0/24`) and the `default` storage
  pool on `/var/lib/libvirt/images`
- adds ufw rules for the VMs (DHCP/DNS in on `virbr0`, routed traffic to and from `192.168.122.0/24`); add-only, like
  `firewall.yml`
- writes the kubelet `systemReserved` drop-in from `kubelet_system_reserved_memory` (16Gi). If it changed, k3s-agent
  restarts once. Keep the VMs' total RAM within it, or pods and VMs compete for the 64 GB

On the Mac:

```bash
brew install virt-manager
virt-manager -c qemu+ssh://ww-user@192.168.0.49/system
```

Or use File → Add Connection: QEMU/KVM, "Connect to remote host over SSH", user `ww-user`, host `192.168.0.49`. Put ISOs in
`/var/lib/libvirt/images` (`scp` them, or `wget` on the node).

VMs are NAT-only: they reach the LAN and the internet, but the LAN reaches them only through the node, for example
`ssh -J ww-user@192.168.0.49 user@192.168.122.x`. Forward a port, or add a bridge on `eno1`, only if a VM needs a LAN
address.

## Full rebuild

`rebuild.yml` runs these plays:

| Play | Runs on | Does |
|---|---|---|
| Preflight | this machine | Checks secrets, tools and that there's one server. Lists every node and asks you to type the server's host name before wiping. |
| Uninstall k3s (`k3s` tag) | `k3s_cluster` | **Uninstalls k3s on every node (agents first). This destroys all cluster data and local-path volumes.** |
| Prepare nodes (`k3s`) | `k3s_cluster` | Stops the legacy host nginx, then runs `prepare-node.yml` and `firewall.yml` |
| Install the k3s server (`k3s`) | `k3s_server` | Installs the server and fetches the kubeconfig to `~/.kube/cluster-gitops.yaml` |
| Join the k3s agents (`k3s`) | `k3s_agent` | Installs each agent against the new server |
| Bootstrap (`cluster` tag) | this machine | Installs Argo CD, creates `vault-kms-credentials`, applies and syncs `bootstrap/root-app.yaml`, syncs `vault`, initializes Vault (`vault operator init`, keys to `.vault-keys.json`), runs `scripts/apply-terraform.sh` (Terraform: `vault-config`, then `minio-config` once MinIO is up) |

```bash
cd ansible
ansible-playbook rebuild.yml --ask-vault-pass                      # full rebuild (asks you to confirm the wipe)
ansible-playbook rebuild.yml --ask-vault-pass --skip-tags k3s      # re-run day-0 steps on the existing cluster
ansible-playbook rebuild.yml --syntax-check                        # validate
```

Afterwards:

1. `export KUBECONFIG=~/.kube/cluster-gitops.yaml` and watch `kubectl -n argocd get applications`.
2. Move the root token and recovery key from `.vault-keys.json` (repo root, git-ignored) into your password manager.
   Re-running the `cluster` tag needs that file (or `VAULT_TOKEN`) to configure an already-initialized Vault.
3. If any seed values were left empty, replace the placeholder secrets in Vault (see the README's secret runbook).
4. Delete any `k3s_node_name` override from `inventory/host_vars` (see "Node name vs host name").

Long-lived AWS resources (KMS key, IAM policy) stay in Terraform: `terraform/vault-kms`.
Vault's configuration and baseline secrets (`terraform/vault-config`) and MinIO's buckets and service users
(`terraform/minio-config`) are Terraform too; the playbook applies them.

### Postgres volumes survive a rebuild

`k3s-uninstall.sh` removes `/var/lib/rancher/k3s`, which holds the default `local-path` volumes, but it does not touch
`/home/k3s-postgres` (`postgres_storage_path`), which holds the `local-path-postgres` volumes. After a rebuild, the old
`pvc-*` directories stay there. Nothing uses them, because new volumes get new names, but they keep taking up disk.

The playbook creates the directory and does not delete anything in it, because those directories may be the only copy
of the old data. Once you know you don't need them, remove them on the node:

```bash
sudo sh -c 'ls -la /home/k3s-postgres && rm -rf /home/k3s-postgres/pvc-*'
```

## Validate

```bash
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook rebuild.yml --syntax-check && ansible-playbook join-agent.yml --syntax-check && ansible-playbook users.yml --syntax-check && ansible-playbook libvirt-host.yml --syntax-check
ansible-lint rebuild.yml join-agent.yml users.yml libvirt-host.yml
```
