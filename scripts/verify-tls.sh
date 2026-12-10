#!/usr/bin/env bash
# Read-only TLS checks for the Gateway certificate (webwizardssoftware-tls,
# issued by cert-manager; see docs/route53-cutover.md).
#
# Usage:
#   scripts/verify-tls.sh [options] [HOST...]
#
# Each HOST is fetched with openssl s_client (SNI = HOST) and must present a
# certificate that is issued by Let's Encrypt, lists HOST in its SANs (exact or
# one-label wildcard) and does not expire within the -d window.
# Default hosts: webwizardssoftware.com argo.webwizardssoftware.com
#   pr-42.poke-db.webwizardssoftware.com jacoblpotter.me
#
# Options:
#   -c ADDR  Connect to ADDR instead of resolving HOST (e.g. the Gateway VIP
#            192.168.0.213 from the LAN); SNI stays HOST.
#   -p PORT  Port (default 443).
#   -d DAYS  Minimum days until expiry (default 30, the renewBefore window).
#   -s       Accept the Let's Encrypt staging issuer (letsencrypt-staging).
#
# Examples:
#   scripts/verify-tls.sh
#   scripts/verify-tls.sh -s -c 192.168.0.213
#   scripts/verify-tls.sh -d 60 portfolio.webwizardssoftware.com www.jacoblpotter.me
set -euo pipefail

connect=""
port=443
days=30
staging=false

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-2}"; }

while getopts ":c:p:d:sh" opt; do
  case "$opt" in
    c) connect="$OPTARG" ;;
    p) port="$OPTARG" ;;
    d) days="$OPTARG" ;;
    s) staging=true ;;
    h) usage 0 ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
case "$days" in ''|*[!0-9]*) echo "-d needs a whole number of days" >&2; exit 2 ;; esac

hosts=("$@")
if [ ${#hosts[@]} -eq 0 ]; then
  hosts=(webwizardssoftware.com argo.webwizardssoftware.com
         pr-42.poke-db.webwizardssoftware.com jacoblpotter.me)
fi

command -v openssl >/dev/null || { echo "openssl is required" >&2; exit 2; }

failures=0
pass() { printf '  ok    %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*"; failures=$((failures + 1)); }

# True when SAN entry $1 covers host $2 (a wildcard matches exactly one label).
san_matches() {
  local san="$1" host="$2"
  [ "$san" = "$host" ] && return 0
  case "$san" in
    '*.'*)
      local rest="${host#*.}"
      [ "$rest" != "$host" ] && [ "${san#\*.}" = "$rest" ] ;;
    *) return 1 ;;
  esac
}

for host in "${hosts[@]}"; do
  target="${connect:-$host}:$port"
  echo "== $host ($target)"

  # </dev/null closes the session after the handshake; s_client exits 0 even
  # when verification fails, so the chain is checked separately below.
  pem="$(openssl s_client -connect "$target" -servername "$host" -showcerts </dev/null 2>/dev/null \
    | sed -n '/-----BEGIN CERTIFICATE-----/,/-----END CERTIFICATE-----/{p;/-----END CERTIFICATE-----/q;}')" || true
  if [ -z "$pem" ]; then
    fail "no certificate from $target"
    continue
  fi

  issuer="$(printf '%s\n' "$pem" | openssl x509 -noout -issuer)"
  case "$issuer" in
    *STAGING*)
      if $staging; then pass "$issuer"; else fail "staging certificate: $issuer (use -s to accept)"; fi ;;
    *"Let's Encrypt"*) pass "$issuer" ;;
    *) fail "unexpected issuer: $issuer" ;;
  esac

  # -text works with OpenSSL and LibreSSL (macOS); -ext does not.
  sans="$(printf '%s\n' "$pem" | openssl x509 -noout -text \
    | sed -n '/Subject Alternative Name/{n;p;}' | tr ',' '\n' | sed -n 's/^ *DNS://p')"
  matched=""
  while read -r san; do
    if [ -n "$san" ] && san_matches "$san" "$host"; then matched="$san"; break; fi
  done <<<"$sans"
  if [ -n "$matched" ]; then
    pass "SAN $matched covers $host"
  else
    fail "$host not in SANs: $(echo "$sans" | paste -sd, -)"
  fi

  not_after="$(printf '%s\n' "$pem" | openssl x509 -noout -enddate | sed 's/^notAfter=//')"
  if printf '%s\n' "$pem" | openssl x509 -noout -checkend $((days * 86400)) >/dev/null; then
    pass "expires $not_after (> $days days)"
  else
    fail "expires $not_after (within $days days)"
  fi

  if ! $staging; then
    verify="$(openssl s_client -connect "$target" -servername "$host" -verify_return_error </dev/null 2>&1 \
      | sed -n 's/^ *Verify return code: //p' | head -n1)" || true
    case "$verify" in
      "0 (ok)") pass "chain verifies" ;;
      *) fail "chain does not verify: ${verify:-no handshake}" ;;
    esac
  fi
done

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
