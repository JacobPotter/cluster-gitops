{{/*
Public (HTTPS listener) + LAN (HTTP listener) HTTPRoute pair.
Call with (dict "root" $ "name" "<route-name>" "routes" <values>).

routes:
  hostPrefix: ""          # prepended to every host, e.g. "pr-42." for previews
  gateway: {name: envoy-gateway, namespace: default}
  backend: {name: <service>, port: <port>}
  public: {hosts: [...]}  # -> HTTPRoute <name>      on sectionName https
  lan:    {hosts: [...]}  # -> HTTPRoute <name>-lan  on sectionName http
A route is skipped when its host list is empty.
*/}}
{{- define "common.httproutes" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $r := .routes -}}
{{- $prefix := $r.hostPrefix | default "" -}}
{{- $gw := $r.gateway | default dict -}}
{{- $backend := required "routes.backend is required" $r.backend -}}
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
