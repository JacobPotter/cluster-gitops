# Observability

Metrics, logs, traces and frontend real-user monitoring (RUM) all land in one Grafana (`http://grafana.webwizards-lab`),
linked to each other: a log line opens its trace, a trace opens its logs and metrics, and an exemplar on a latency graph
opens the slow request's trace.

```mermaid
graph LR
  Browser[Browsers: Faro SDK] -->|rum.webwizardssoftware.com / rum.webwizards-lab| GW
  Apps[Apps: OTel SDK] -->|OTLP 4317/4318| GW[Alloy gateway]
  Envoy[Envoy: traces] -->|OTLP 4317| GW
  GW -->|traces| Tempo
  GW -->|OTLP + Faro logs, k8s events| Loki
  GW -->|OTLP metrics| Prom[Prometheus]
  Tempo -->|span metrics, service graph| Prom
  Node[Alloy node DaemonSet: pod logs, journald] --> Loki
  Prom -->|scrapes annotated pods + extra jobs| Targets[Services]
  Grafana --> Prom & Loki & Tempo
```

| Signal | Store | Chart | Retention | Where |
|---|---|---|---|---|
| Metrics | Prometheus | `platform/prometheus` | 30d or 35GB | 40Gi on `webwizards-lab-2` |
| Logs | Loki (monolithic, filesystem) | `platform/loki` | 14d | 40Gi on `webwizards-lab-2` |
| Traces | Tempo (single binary, local) | `platform/tempo` | 7d | 20Gi on `webwizards-lab-2` |
| Collection | Alloy | `platform/alloy` | — | `alloy-node` on every node; `alloy-gateway` on `webwizards-lab-2` |
| Dashboards, alerts | Grafana | `platform/grafana` | — | `webwizards-lab-1` |

The stateful parts run on the node labelled `webwizardssoftware.com/observability=true` (`webwizards-lab-2`, large NVMe
disk), so telemetry never competes with application data for the server's small root disk (#118). Losing that node loses
telemetry history, not application data. See [node-placement.md](node-placement.md).

Nothing that serves traffic may depend on `alloy-gateway` being up. Envoy reaches it for traces through the
`alloy-gateway` `Backend` (`platform/envoy-gateway/templates/tracing-backend.yaml`), a DNS name. With a Service
`backendRefs` entry, Envoy Gateway sets the Gateway to `Accepted=False` when the Service has no ready endpoints, which
takes every `*.webwizards-lab` name down with it. The same applies to the other `EnvoyProxy` telemetry sinks.

## Sources

- **Metrics**: Prometheus scrapes every pod or Service annotated `prometheus.io/scrape: "true"` (with `prometheus.io/port`
  and `prometheus.io/path`), plus `extraScrapeConfigs` in `platform/prometheus/values.yaml` for targets annotations can't
  describe: Argo CD, CloudNativePG, Vault (`?format=prometheus`) and MetalLB (HTTPS behind kube-rbac-proxy).
- **Pod logs**: `alloy-node` tails `/var/log/pods` on each node. Labels: `namespace`, `pod`, `container`, `app`, `node`,
  `level` (from JSON logs), `cluster`. A JSON `trace_id` field becomes structured metadata.
- **Node logs**: the systemd journal (`job="node-journal"`, labels `unit`, `syslog_identifier`, `level`, `node`): k3s,
  the kernel (AppArmor denials, #117), ssh and the rest of the host.
- **Kubernetes events**: `job="kubernetes-events"` (from `alloy-gateway`).
- **Edge**: Envoy access logs are JSON on stdout (with `trace_id`), and Envoy starts a trace for every request
  (`platform/envoy-gateway/templates/envoyproxy.yaml`, 100% sampling).
- **Apps (OTel)**: OTLP to `http://alloy-gateway.monitoring:4318` (HTTP) or `alloy-gateway.monitoring:4317` (gRPC).
  Traces go to Tempo, logs to Loki, metrics to Prometheus. `k8sattributes` adds namespace, pod, deployment and node.
- **Frontends (Faro)**: browsers send to `https://rum.webwizardssoftware.com` (public) or `http://rum.webwizards-lab`
  (LAN), rate-limited to 120 requests/min per client IP. Faro logs are labelled `job="faro"`, `app_name`,
  `app_environment` and `kind` (`measurement`, `exception`, `event`, `log`).

## Conventions

- **`deployment.environment`** (OTel resource attribute and Faro `app.environment`): `prod`, `preview` (PR previews) or
  `lan` (served from `*.webwizards-lab`). **`lan` is reserved for testing, including future load tests**, so filter it out
  of production views. Faro picks the value from the page's hostname.
- **`service.name`**: the component, for example `poke-db-api`, `poke-db-worker`, `wwsd-contact`.
- **`service.version`**: the image's git SHA (CI passes it as a build argument).
- **Logs**: JSON on stdout with `level`, `msg` and, inside a request, `trace_id` and `span_id`.

## Add something

- **A metrics endpoint**: annotate the pod (`common.workload` → `podAnnotations`). Use `extraScrapeConfigs` only when
  annotations can't express it.
- **An app with OTel**: set `OTEL_EXPORTER_OTLP_ENDPOINT=http://alloy-gateway.monitoring:4318`, `OTEL_SERVICE_NAME` and
  `OTEL_RESOURCE_ATTRIBUTES=deployment.environment=<env>` in the chart, and initialise the SDK in the app (traces,
  metrics, logs). Nothing to change in the cluster.
- **A frontend with Faro**: point the Faro SDK at the RUM URL for the page's environment, and add the site's origin to
  `cors_allowed_origins` in `platform/alloy/values.yaml` if it isn't covered by the existing wildcards. Sites with a CSP
  need `connect-src` for both RUM hosts.
- **An alert**: add a rule to `platform-rules.yaml` in `platform/grafana/values.yaml` (Grafana-managed, Slack). The chart
  renders the `alerting` block as a Helm template, so rule text can't contain `{{`.
- **A dashboard**: a grafana.com ID under `dashboards.platform`, or JSON in `platform/grafana/dashboards/` mounted by
  `templates/dashboard-observability.yaml`.

## Useful queries

```logql
{namespace="poke-db", app="api"} | json | level="ERROR"           # app errors
{job="node-journal", syslog_identifier="kernel"} |= "apparmor"     # AppArmor denials (#117)
{namespace="envoy-gateway-system"} | json | response_code >= 500    # 5xx at the edge
{job="faro", kind="exception", app_environment="prod"}              # frontend errors in production
```

```traceql
{ resource.service.name = "poke-db-api" && status = error }
{ duration > 1s && resource.deployment.environment = "prod" }
```

Dashboards: **Observability** folder (Frontend (Faro), Services (traces RED)), **Platform** folder (Envoy Gateway,
CloudNativePG, Argo CD, Vault, cert-manager, MinIO, Kubernetes events, app logs), plus the Kubernetes and node dashboards
in the General folder.

## Limits

- Everything is single-instance. If `webwizards-lab-2` is down, collection stops (the Alloy node agents buffer briefly)
  and history is unavailable until it returns.
- Alerts are sent by Grafana on `webwizards-lab-1`; they can't be sent while that node or the internet connection is down.
- Vault telemetry takes effect after a manual Vault sync and a `vault-0` restart (its StatefulSet uses `OnDelete`).
