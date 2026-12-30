{{/*
Environment for every Medusa container. medusa-config.ts refuses to start in
production without DATABASE_URL, REDIS_URL, JWT_SECRET and COOKIE_SECRET.
*/}}
{{- define "herbal-natural.medusaEnv" -}}
env:
  # The root filesystem is read-only, and the Medusa CLI writes under HOME.
  - name: HOME
    value: /tmp
  - name: MEDUSA_DISABLE_TELEMETRY
    value: "true"
  - name: REDIS_URL
    value: redis://redis:6379
  # The shop, for links in emails
  - name: STOREFRONT_URL
    value: {{ .Values.web.env.SITE_URL | quote }}
  {{- range $name, $value := .Values.medusa.env }}
  - name: {{ $name }}
    value: {{ $value | quote }}
  {{- end }}
  {{- $s3 := dict "S3_ACCESS_KEY_ID" "AWS_ACCESS_KEY_ID" "S3_SECRET_ACCESS_KEY" "AWS_SECRET_ACCESS_KEY" "S3_BUCKET" "S3_BUCKET" "S3_ENDPOINT" "S3_ENDPOINT" "S3_REGION" "S3_REGION" }}
  {{- range $env := keys $s3 | sortAlpha }}
  - name: {{ $env }}
    valueFrom:
      secretKeyRef:
        name: medusa-s3
        key: {{ get $s3 $env }}
  {{- end }}
envFrom:
  - secretRef:
      name: medusa-secrets
  - secretRef:
      name: medusa-database
  - secretRef:
      name: medusa-stripe
  {{- if not .Values.mailCatcher.enabled }}
  - secretRef:
      name: medusa-smtp
  {{- end }}
{{- end -}}

{{- define "herbal-natural.medusaSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop:
    - ALL
{{- end -}}

{{/* UID 1000 is `node` in the official Node images. */}}
{{- define "herbal-natural.medusaPodSecurityContext" -}}
runAsNonRoot: true
runAsUser: 1000
runAsGroup: 1000
seccompProfile:
  type: RuntimeDefault
{{- end -}}
