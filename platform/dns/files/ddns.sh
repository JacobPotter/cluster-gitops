#!/usr/bin/env bash
# Route53 DDNS: keep the apex A record of each managed zone on the public IP.
#
# Input (environment):
#   DDNS_RECORDS   One "<fqdn> <zone>" pair per line. Only apex records are
#                  accepted (fqdn == zone); anything else is refused.
#   DDNS_IP_URL    Public IP source (default: https://checkip.amazonaws.com).
#   DDNS_TTL       TTL for a record that does not exist yet (default: 300).
#                  Existing records keep their TTL.
#   AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY  ddns-updater IAM user keys.
#
# Idempotent: a record is UPSERTed only when its value differs from the public
# IP. Needs only bash, curl and the aws CLI (amazon/aws-cli image).
set -euo pipefail

IP_URL="${DDNS_IP_URL:-https://checkip.amazonaws.com}"
DEFAULT_TTL="${DDNS_TTL:-300}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-2}"
export AWS_PAGER=""

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

# Public unicast IPv4 only: an error page, an IPv6 answer or a private/reserved
# address must never be written to public DNS.
valid_public_ipv4() {
  local ip="$1" a b c octet
  [[ "${ip}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  for octet in "${BASH_REMATCH[@]:1}"; do
    [[ "${octet}" =~ ^(0|[1-9][0-9]*)$ ]] || return 1 # no leading zeros
    (( octet <= 255 )) || return 1
  done
  IFS=. read -r a b c _ <<< "${ip}"
  (( a == 0 || a == 10 || a == 127 || a >= 224 )) && return 1
  (( a == 100 && b >= 64 && b <= 127 )) && return 1
  (( a == 169 && b == 254 )) && return 1
  (( a == 172 && b >= 16 && b <= 31 )) && return 1
  (( a == 192 && b == 168 )) && return 1
  (( a == 192 && b == 0 && (c == 0 || c == 2) )) && return 1
  (( a == 198 && (b == 18 || b == 19) )) && return 1
  (( a == 198 && b == 51 && c == 100 )) && return 1
  (( a == 203 && b == 0 && c == 113 )) && return 1
  return 0
}

valid_name() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]
}

if [[ -z "${DDNS_RECORDS:-}" ]]; then
  log "ERROR: DDNS_RECORDS is empty"
  exit 1
fi
if ! [[ "${DEFAULT_TTL}" =~ ^[1-9][0-9]{0,5}$ ]]; then
  log "ERROR: DDNS_TTL must be a positive integer, got '${DEFAULT_TTL}'"
  exit 1
fi

ip="$(curl -fsS --max-time 10 --retry 2 --retry-delay 2 "${IP_URL}" | tr -d '[:space:]')" || ip=""
if ! valid_public_ipv4 "${ip}"; then
  log "ERROR: ${IP_URL} returned '${ip:0:64}', not a public IPv4 address; nothing changed"
  exit 1
fi
log "public IP ${ip}"

failed=0
while read -r name zone extra; do
  [[ -z "${name}" || "${name}" == \#* ]] && continue
  name="${name%.}"; name="${name,,}"
  zone="${zone%.}"; zone="${zone,,}"
  if [[ -n "${extra:-}" ]] || ! valid_name "${name}" || ! valid_name "${zone}"; then
    log "ERROR: malformed entry '${name} ${zone} ${extra:-}'"
    failed=1
    continue
  fi
  if [[ "${name}" != "${zone}" ]]; then
    log "ERROR: ${name} is not the apex of ${zone}; only apex records are managed"
    failed=1
    continue
  fi

  zone_id="$(aws route53 list-hosted-zones-by-name --dns-name "${zone}." --max-items 1 \
    --query "HostedZones[?Name=='${zone}.' && Config.PrivateZone==\`false\`].Id | [0]" --output text)" || {
    log "ERROR: ${zone}: cannot look up the hosted zone (credentials?)"
    failed=1
    continue
  }
  zone_id="${zone_id#/hostedzone/}"
  if [[ -z "${zone_id}" || "${zone_id}" == "None" ]]; then
    log "ERROR: ${zone}: no public hosted zone found"
    failed=1
    continue
  fi

  current="$(aws route53 list-resource-record-sets --hosted-zone-id "${zone_id}" \
    --start-record-name "${name}." --start-record-type A --max-items 1 \
    --query "ResourceRecordSets[?Name=='${name}.' && Type=='A'] | [0].[TTL, join(',', ResourceRecords[].Value || \`[]\`)]" \
    --output text)" || {
    log "ERROR: ${name}: cannot read the A record"
    failed=1
    continue
  }
  ttl="${current%%$'\t'*}"
  value="${current#*$'\t'}"
  if [[ "${current}" == "None" || -z "${current}" ]]; then
    ttl="${DEFAULT_TTL}"
    value=""
  fi
  [[ "${ttl}" =~ ^[0-9]+$ ]] || ttl="${DEFAULT_TTL}"

  if [[ "${value}" == "${ip}" ]]; then
    log "${name}: unchanged (${ip})"
    continue
  fi

  batch="$(printf '{"Comment":"ddns-updater","Changes":[{"Action":"UPSERT","ResourceRecordSet":{"Name":"%s.","Type":"A","TTL":%d,"ResourceRecords":[{"Value":"%s"}]}}]}' \
    "${name}" "${ttl}" "${ip}")"
  if change_id="$(aws route53 change-resource-record-sets --hosted-zone-id "${zone_id}" \
    --change-batch "${batch}" --query 'ChangeInfo.Id' --output text)"; then
    log "${name}: updated ${value:-<none>} -> ${ip} (${change_id##*/})"
    if ! timeout 120 aws route53 wait resource-record-sets-changed --id "${change_id}"; then
      log "WARN: ${name}: change ${change_id##*/} not INSYNC yet"
    fi
  else
    log "ERROR: ${name}: UPSERT failed"
    failed=1
  fi
done <<< "${DDNS_RECORDS}"

exit "${failed}"
