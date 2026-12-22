# Node placement

The cluster has more than one node (#141), so the scheduler can put any pod on any node. Volumes from `local-path` and
`local-path-postgres` live on one node's disk, and Open WebUI needs the Ollama that runs on its host. This page records
where each workload that depends on its node must run, and how the charts enforce it (#129).

## Nodes

| Host | Kubernetes node name | IP | Role | Labels |
|---|---|---|---|---|
| `webwizards-lab-1` | `potter-dev-lab` | `192.168.0.213` | k3s server (SQLite) | `webwizardssoftware.com/ollama=true`, `webwizardssoftware.com/stateful=true` |
| `webwizards-lab-2` | `webwizards-lab-2` | `192.168.0.49` | k3s agent | `webwizardssoftware.com/observability=true` |

`webwizards-lab-1` was called `potter-dev-lab`. Its OS hostname changed, but k3s still registers the old name
(`k3s_node_name` in `ansible/inventory/host_vars/webwizards-lab-1/main.yml`). Every existing local-path PV has node
affinity on `kubernetes.io/hostname=potter-dev-lab`, so changing the Kubernetes node name would leave those volumes
without a node. The next full rebuild drops the override, and the name becomes `webwizards-lab-1`.

Ansible sets the labels (`k3s_node_labels` in each host's `host_vars`). k3s applies `node-label` again on every start
and never removes a label, so delete a label from the host vars **and** with `kubectl label node <name> <key>-`.

## Labels

Labels describe a node's role, not its name (`docs/terraform-iac-roadmap.md`: no node hostnames in shared manifests).

- **`webwizardssoftware.com/ollama=true`**: Ollama runs on this host and listens on port 11434.
- **`webwizardssoftware.com/stateful=true`**: this node may hold node-local volumes. Its `/home/k3s-postgres` (the
  `local-path-postgres` base path) and its k3s data directory are on fast local disk.
- **`webwizardssoftware.com/observability=true`**: this node holds the observability data (Prometheus, Loki, Tempo).
  It's the node with the large root disk, so metrics, logs and traces never compete with the stateful workloads for the
  server's small root disk (#118). Losing it loses telemetry history, not application data.

## Placement policy

| Workload | Storage | Selector | Where it's set | Why |
|---|---|---|---|---|
| Open WebUI | `open-webui-data`, 10Gi `local-path` | `ollama` | `apps/open-webui/values.yaml` `nodeSelector` | Reaches Ollama at `status.hostIP` |
| poke-db Postgres (CNPG, 2 instances in prod, 1 in previews) | 2Gi per instance, `local-path-postgres` | `stateful` | `apps/poke-db/values.yaml` `postgres.nodeSelector` (rendered as `spec.affinity.nodeSelector`) | Node-bound volumes |
| poke-db Redis | `redis-pvc`, 2Gi `local-path` | `stateful` | `apps/poke-db/values.yaml` `redis.nodeSelector` | Node-bound volume; holds the ingestion stream |
| Herbal Natural Postgres (CNPG, 1 instance) | 5Gi, `local-path-postgres` | `stateful` | `apps/herbal-natural/values.yaml` `statefulNodeSelector` | Node-bound volume |
| Herbal Natural Redis | `redis-pvc`, 1Gi `local-path` | `stateful` | `apps/herbal-natural/values.yaml` `statefulNodeSelector` | Node-bound volume |
| MinIO | `minio-pvc`, 10Gi `local-path` | `stateful` | `platform/minio/values.yaml` `nodeSelector` | Node-bound volume |
| Vault | data, 10Gi `local-path` | `stateful` | `platform/vault/values.yaml` `vault.server.nodeSelector` | Node-bound volume (file storage) |
| Prometheus server | 40Gi `local-path` | `observability` | `platform/prometheus/values.yaml` `prometheus.server.nodeSelector` | Node-bound volume; large disk |
| Grafana | 5Gi `local-path` | `stateful` | `platform/grafana/values.yaml` `grafana.nodeSelector` | Node-bound volume |

The poke-db values also apply to PR previews (`bootstrap/files/poke-db-previews.yaml`), so preview databases and Redis
volumes are created on a stateful node too.

**Not pinned, on purpose:** stateless Deployments (poke-db api, worker and frontend, portfolio, wwsd-site, Argo CD,
cert-manager, operators), Blocky and k8s-gateway (no volumes), and DaemonSets such as `metallb-speaker` and
`node-exporter`, which must run everywhere.

`charts/common` supports `nodeSelector`, `affinity` and `tolerations` on every `common.workload`. A new chart with a PVC
should set `nodeSelector: {webwizardssoftware.com/stateful: "true"}`, unless it uses storage that isn't tied to one node.

## Failure behaviour

- **A labelled node is down.** Pinned pods stay `Pending`. They don't move to another node, and their data stays on
  the down node until it returns. Placement alone gives no failover. Postgres failover across nodes is #132, and the
  storage spike (#133) covers the rest.
- **Two CNPG instances on one node** protect against a crashed instance, but not against losing the node.
- **Blocky moves.** The `dns` VIP (`192.168.0.214`) uses `externalTrafficPolicy: Local`, so MetalLB announces it from
  whichever node runs Blocky. The Gateway VIP (`192.168.0.215`) behaves the same with Envoy. Neither is a node IP (#125),
  so a move is safe. Run `scripts/verify-lan-dns.sh` after a move.
- **Existing pods don't rebalance** when a node joins. Selectors only matter when a pod is scheduled again or a PVC is
  created, for example after a rebuild.

## Open questions

- The HDD on future nodes: whether it holds anything (MinIO bulk data, backups) is decided in #123 and #133. It must
  never hold etcd or Postgres data.
- Once storage can move between nodes (#133), the `stateful` selector can be relaxed per workload.
