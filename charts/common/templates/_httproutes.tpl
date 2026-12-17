{{/*
Public (HTTPS listener) + LAN (HTTP listener) HTTPRoute pair.
Call with (dict "root" $ "name" "<route-name>" "routes" <values>).

routes:
  hostPrefix: ""          # prepended to every host, e.g. "pr-42." for previews
  gateway: {name: envoy-gateway, namespace: default}
  backend: {name: <service>, port: <port>}
  public: {hosts: [...]}  # -> HTTPRoute <name>      on sectionName https
  lan:    {hosts: [...]}  # -> HTTPRoute <name>-lan  on sectionName http
  links: true             # Argo CD UI links, see below
A route is skipped when its host list is empty.

Each host gets a link.argocd.argoproj.io/<host> annotation, which Argo CD shows
as an external URL on the Application (tile and details page); it does not
infer URLs from HTTPRoutes itself. A host on both routes is linked once, over
http on the LAN route: LAN hosts (*.webwizards-lab) have no certificate. Set
links: false for routes that are not pages, such as an ingest endpoint.
*/}}
{{- define "common.httproutes" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $r := .routes -}}
{{- $prefix := $r.hostPrefix | default "" -}}
{{- $gw := $r.gateway | default dict -}}
{{- $backend := required "routes.backend is required" $r.backend -}}
{{- $links := ternary $r.links true (hasKey $r "links") -}}
{{- $lanHosts := (get $r "lan" | default dict).hosts | default list -}}
{{- $first := true -}}
{{- range $kind := list "public" "lan" }}
{{- $cfg := get $r $kind | default dict }}
{{- if $cfg.hosts }}
{{- if not $first }}
---
{{- end }}
{{- $first = false }}
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: {{ $name }}{{ if eq $kind "lan" }}-lan{{ end }}
  labels:
    {{- include "common.labels" (dict "root" $root "name" $name) | nindent 4 }}
  {{- $annotations := dict }}
  {{- if $links }}
  {{- range $cfg.hosts }}
  {{- if or (eq $kind "lan") (not (has . $lanHosts)) }}
  {{- $host := printf "%s%s" $prefix . }}
  {{- $_ := set $annotations (printf "link.argocd.argoproj.io/%s" $host) (printf "%s://%s" (ternary "https" "http" (eq $kind "public")) $host) }}
  {{- end }}
  {{- end }}
  {{- end }}
  {{- with $annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  parentRefs:
    - name: {{ $gw.name | default "envoy-gateway" }}
      namespace: {{ $gw.namespace | default "default" }}
      sectionName: {{ ternary "https" "http" (eq $kind "public") }}
  hostnames:
    {{- range $cfg.hosts }}
    - {{ printf "%s%s" $prefix . | quote }}
    {{- end }}
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /
      backendRefs:
        - name: {{ required "routes.backend.name is required" $backend.name }}
          port: {{ required "routes.backend.port is required" $backend.port }}
{{- end }}
{{- end }}
{{- end }}
