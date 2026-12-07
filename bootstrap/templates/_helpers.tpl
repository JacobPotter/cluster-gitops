{{- define "bootstrap.notificationAnnotations" -}}
notifications.argoproj.io/subscribe.on-sync-running.github: ""
notifications.argoproj.io/subscribe.on-sync-succeeded.github: ""
notifications.argoproj.io/subscribe.on-sync-failed.github: ""
notifications.argoproj.io/subscribe.on-health-degraded.github: ""
{{- end }}
