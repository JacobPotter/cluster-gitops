{{/*
Vault Secrets Operator resources: one VaultAuth plus a VaultStaticSecret per entry.
Call with (dict "root" $ "name" "<app>" "vault" <values>).

vault:
  authName: <app>-auth          # default
  role: <vault k8s auth role>   # required
  serviceAccount: default
  connectionRef: vault/default
  authMount: kubernetes
  secrets:
    - name: <VaultStaticSecret name>
      path: <kv-v2 path>
      destination: <k8s Secret name>   # defaults to name
      destinationLabels: <map>         # optional, labels for the destination Secret
      type: <k8s Secret type>          # optional, e.g. kubernetes.io/dockerconfigjson
      transformation: <raw VSO destination.transformation>   # optional
      mount: secret
      rolloutRestartTargets: [{kind: Deployment, name: api}]
*/}}
{{- define "common.vault" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $v := .vault -}}
{{- $authName := $v.authName | default (printf "%s-auth" $name) -}}
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultAuth
metadata:
  name: {{ $authName }}
  labels:
    {{- include "common.labels" (dict "root" $root "name" $name) | nindent 4 }}
spec:
  vaultConnectionRef: {{ $v.connectionRef | default "vault/default" }}
  method: kubernetes
  mount: {{ $v.authMount | default "kubernetes" }}
  kubernetes:
    role: {{ required "vault.role is required" $v.role }}
    serviceAccount: {{ $v.serviceAccount | default "default" }}
{{- range $v.secrets }}
---
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultStaticSecret
metadata:
  name: {{ .name }}
  labels:
    {{- include "common.labels" (dict "root" $root "name" $name) | nindent 4 }}
spec:
  vaultAuthRef: {{ $authName }}
  mount: {{ .mount | default "secret" }}
  type: kv-v2
  path: {{ required "vault.secrets[].path is required" .path }}
  destination:
    name: {{ .destination | default .name }}
    create: true
    overwrite: true
    {{- with .destinationLabels }}
    labels:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    {{- with .type }}
    type: {{ . }}
    {{- end }}
    {{- with .transformation }}
    transformation:
      {{- toYaml . | nindent 6 }}
    {{- end }}
  {{- with .rolloutRestartTargets }}
  rolloutRestartTargets:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end }}
{{- end }}
