{{/*
Workload helpers. Each takes (dict "root" $ "name" "<component>" "spec" <component values>).

Component values:
  image:            {repository, tag, pullPolicy (omitted -> Kubernetes default)}
  replicas:         int (default 1)
  revisionHistoryLimit: int, old ReplicaSets to keep (default 3; 0 is honored)
  strategy:         raw Deployment strategy
  podAnnotations:   raw map added to the pod template metadata
  serviceAccountName, terminationGracePeriodSeconds
  nodeSelector:     map of node labels the pod must match (placement; see docs/node-placement.md)
  affinity, tolerations: raw pod scheduling fields
  automountServiceAccountToken: bool (omitted -> Kubernetes default)
  imagePullSecrets: list of Secret names (dockerconfigjson) for private registries
  podSecurityContext, securityContext, resources: raw
  initContainers:   raw list
  command, args:    raw lists
  ports:            raw container ports list
  env, envFrom:     raw lists
  startupProbe, readinessProbe, livenessProbe: raw
  lifecycle:        raw container lifecycle hooks
  volumeMounts, volumes: raw lists (in addition to persistence)
  persistence:      {claimName, size, accessModes, volumeName, mountPath}
                    -> renders a PVC and mounts it into the container
  service:          {type, ports: raw list, annotations, externalTrafficPolicy}
                    -> renders a Service named <component>
*/}}

{{- define "common.deployment" -}}
{{- $name := .name -}}
{{- $s := .spec -}}
{{- $p := $s.persistence -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $name }}
  labels:
    {{- include "common.labels" . | nindent 4 }}
spec:
  replicas: {{ $s.replicas | default 1 }}
  revisionHistoryLimit: {{ ternary $s.revisionHistoryLimit 3 (hasKey $s "revisionHistoryLimit") }}
  {{- with $s.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "common.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "common.labels" . | nindent 8 }}
      {{- with $s.podAnnotations }}
      annotations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
    spec:
      {{- with $s.serviceAccountName }}
      serviceAccountName: {{ . }}
      {{- end }}
      {{- if hasKey $s "automountServiceAccountToken" }}
      automountServiceAccountToken: {{ $s.automountServiceAccountToken }}
      {{- end }}
      {{- with $s.imagePullSecrets }}
      imagePullSecrets:
        {{- range . }}
        - name: {{ . }}
        {{- end }}
      {{- end }}
      {{- with $s.podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $s.terminationGracePeriodSeconds }}
      terminationGracePeriodSeconds: {{ . }}
      {{- end }}
      {{- with $s.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $s.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $s.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $s.initContainers }}
      initContainers:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: {{ $name }}
          image: {{ include "common.image" $s.image }}
          {{- with $s.image.pullPolicy }}
          imagePullPolicy: {{ . }}
          {{- end }}
          {{- with $s.command }}
          command:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.args }}
          args:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.ports }}
          ports:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.env }}
          env:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.envFrom }}
          envFrom:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- if or $p $s.volumeMounts }}
          volumeMounts:
            {{- if $p }}
            - name: {{ $p.volumeName | default "data" }}
              mountPath: {{ required "persistence.mountPath is required" $p.mountPath }}
            {{- end }}
            {{- with $s.volumeMounts }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
          {{- end }}
          {{- with $s.startupProbe }}
          startupProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.readinessProbe }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.livenessProbe }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $s.lifecycle }}
          lifecycle:
            {{- toYaml . | nindent 12 }}
          {{- end }}
      {{- if or $p $s.volumes }}
      volumes:
        {{- if $p }}
        - name: {{ $p.volumeName | default "data" }}
          persistentVolumeClaim:
            claimName: {{ $p.claimName | default (printf "%s-data" $name) }}
        {{- end }}
        {{- with $s.volumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
{{- end }}

{{- define "common.service" -}}
{{- $svc := .spec.service -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ .name }}
  labels:
    {{- include "common.labels" . | nindent 4 }}
  {{- with $svc.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  type: {{ $svc.type | default "ClusterIP" }}
  {{- with $svc.externalTrafficPolicy }}
  externalTrafficPolicy: {{ . }}
  {{- end }}
  selector:
    {{- include "common.selectorLabels" . | nindent 4 }}
  ports:
    {{- toYaml (required "service.ports is required" $svc.ports) | nindent 4 }}
{{- end }}

{{- define "common.pvc" -}}
{{- $p := .spec.persistence -}}
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: {{ $p.claimName | default (printf "%s-data" .name) }}
  labels:
    {{- include "common.labels" . | nindent 4 }}
spec:
  accessModes:
    {{- toYaml ($p.accessModes | default (list "ReadWriteOnce")) | nindent 4 }}
  resources:
    requests:
      storage: {{ required "persistence.size is required" $p.size }}
{{- end }}

{{/*
Convenience: Deployment + optional Service + optional PVC for one component.
*/}}
{{- define "common.workload" -}}
{{ include "common.deployment" . }}
{{- if .spec.service }}
---
{{ include "common.service" . }}
{{- end }}
{{- if .spec.persistence }}
---
{{ include "common.pvc" . }}
{{- end }}
{{- end }}
