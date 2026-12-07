{{/*
S3 connection env for the poke-db API and refresh-db (MinIO bucket poke-assets).
Credentials come from the poke-db-worker MinIO service user, written to Vault at
secret/poke-db/minio by terraform/minio-config and synced into assets.secretName.
The Vault keys use AWS names; the app reads S3_*.
Call with (dict "root" $ "optional" <bool>). optional: true lets the API start
without the Secret (it then serves everything except /api/v1/assets/*).
*/}}
{{- define "poke-db.s3Env" -}}
{{- $root := .root -}}
{{- $optional := .optional | default false -}}
{{- $keys := dict
  "S3_ENDPOINT" "S3_ENDPOINT"
  "S3_BUCKET" "S3_BUCKET"
  "S3_REGION" "S3_REGION"
  "S3_ACCESS_KEY" "AWS_ACCESS_KEY_ID"
  "S3_SECRET_KEY" "AWS_SECRET_ACCESS_KEY"
}}
{{- range $env := keys $keys | sortAlpha }}
- name: {{ $env }}
  valueFrom:
    secretKeyRef:
      name: {{ required "assets.secretName is required" $root.Values.assets.secretName }}
      key: {{ get $keys $env }}
      {{- if $optional }}
      optional: true
      {{- end }}
{{- end }}
- name: S3_PREFIX
  value: {{ $root.Values.assets.prefix | default "" | quote }}
{{- end -}}
