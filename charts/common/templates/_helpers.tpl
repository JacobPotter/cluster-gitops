{{/*
Standard labels. Call with (dict "root" $ "name" "<component>").
`app: <name>` is kept as the selector label so Services and selectors stay readable.
*/}}
{{- define "common.labels" -}}
app: {{ .name }}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/part-of: {{ .root.Chart.Name }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}

{{- define "common.selectorLabels" -}}
app: {{ .name }}
{{- end }}

{{/*
Image reference from {repository, tag}.
*/}}
{{- define "common.image" -}}
{{- printf "%s:%s" (required "image.repository is required" .repository) (.tag | default "latest") -}}
{{- end }}

{{/*
ConfigMap. Call with (dict "root" $ "name" "<configmap-name>" "data" <map>).
*/}}
{{- define "common.configmap" -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .name }}
  labels:
    {{- include "common.labels" . | nindent 4 }}
data:
  {{- range $k, $v := .data }}
  {{ $k }}: {{ $v | quote }}
  {{- end }}
{{- end }}
