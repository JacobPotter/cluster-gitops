#!/usr/bin/env bash
# Read-only checks for the LAN DNS (Blocky at the MetalLB dns VIP; see the
# README's LAN DNS section and router runbook).
#
# Usage:
#   scripts/verify-lan-dns.sh [options]
#
# Checks, against SERVER:
#   - an ad domain is blocked (0.0.0.0) and a public name resolves
#   - grafana.ZONE answers with the Gateway VIP; an unknown ZONE name is NXDOMAIN
#   - queries over TCP work
#   - each node record (-H) answers with its address
#   - a public webwizardssoftware.com name gets its public (non-LAN) answer
# and, on this machine (macOS scutil or Linux resolvectl):
#   - SERVER is the first resolver
#   - no IPv6 DNS server is configured, which would let clients bypass Blocky
#
# Options:
#   -s SERVER   Blocky address (default 192.168.0.214).
#   -g VIP      Expected Gateway VIP for ZONE names (default 192.168.0.215).
#   -z ZONE     LAN zone served by k8s_gateway (default webwizards-lab).
#   -H NAME=IP  Expected node record (repeatable). Default: the two
#               webwizards-lab-N.home.arpa records in platform/dns/values.yaml.
#   -L          Skip the local resolver checks (e.g. when run on a node, which
#               must not resolve through Blocky).
#
# Examples:
#   scripts/verify-lan-dns.sh
#   scripts/verify-lan-dns.sh -g 192.168.0.213     # before the #125 VIP cutover
set -euo pipefail

server=192.168.0.214
vip=192.168.0.215
zone=webwizards-lab
local_checks=true
nodes=()

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-2}"; }

while getopts ":s:g:z:H:Lh" opt; do
  case "$opt" in
    s) server="$OPTARG" ;;
    g) vip="$OPTARG" ;;
    z) zone="$OPTARG" ;;
    H) nodes+=("$OPTARG") ;;
    L) local_checks=false ;;
    h) usage 0 ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -eq 0 ] || usage

if [ ${#nodes[@]} -eq 0 ]; then
  nodes=(webwizards-lab-1.home.arpa=192.168.0.213 webwizards-lab-2.home.arpa=192.168.0.49)
fi

command -v dig >/dev/null || { echo "dig is required" >&2; exit 2; }

failures=0
pass() { printf '  ok    %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*"; failures=$((failures + 1)); }

# First A record for $1 from SERVER; extra dig options follow.
query() {
  local name="$1"; shift
  dig @"$server" "$name" A +short +time=3 +tries=1 "$@" 2>/dev/null | grep -E '^[0-9.]+$' | head -n1 || true
}

# Expect name $1 to answer $2.
expect_a() {
  local got
  got="$(query "$1")"
  if [ "$got" = "$2" ]; then pass "$1 -> $got"; else fail "$1 -> ${got:-no answer} (want $2)"; fi
}

echo "== Blocky at $server"
expect_a ad.doubleclick.net 0.0.0.0

got="$(query example.com)"
case "$got" in
  ''|0.0.0.0) fail "example.com -> ${got:-no answer} (want a public address)" ;;
  *) pass "example.com -> $got" ;;
esac

got="$(query example.com +tcp)"
if [ -n "$got" ]; then pass "TCP query answered ($got)"; else fail "no answer over TCP"; fi

got="$(query argocd.webwizardssoftware.com)"
case "$got" in
  '') fail "argocd.webwizardssoftware.com -> no answer" ;;
  10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*) fail "argocd.webwizardssoftware.com -> $got (want the public answer)" ;;
  *) pass "argocd.webwizardssoftware.com -> $got (public)" ;;
esac

echo "== Zone $zone (k8s_gateway)"
expect_a "grafana.$zone" "$vip"
status="$(dig @"$server" "nope.$zone" A +time=3 +tries=1 2>/dev/null | sed -n 's/.*status: \([A-Z]*\).*/\1/p' | head -n1)"
if [ "$status" = NXDOMAIN ]; then pass "nope.$zone -> NXDOMAIN"; else fail "nope.$zone -> ${status:-no answer} (want NXDOMAIN)"; fi

echo "== Node records"
for entry in "${nodes[@]}"; do
  case "$entry" in
    *=*) expect_a "${entry%%=*}" "${entry#*=}" ;;
    *) echo "-H needs NAME=IP, got: $entry" >&2; exit 2 ;;
  esac
done

if $local_checks; then
  echo "== This machine's resolvers"
  if command -v scutil >/dev/null; then
    resolvers="$(scutil --dns | sed -n '/^resolver #1$/,/^$/p' | sed -n 's/.*nameserver\[[0-9]*\] : //p')"
  elif command -v resolvectl >/dev/null; then
    resolvers="$(resolvectl dns 2>/dev/null | sed 's/^[^:]*://' | tr ' ' '\n' | sed '/^$/d')"
  else
    resolvers="$(sed -n 's/^nameserver *//p' /etc/resolv.conf)"
  fi
  first="$(printf '%s\n' "$resolvers" | head -n1)"
  if [ "$first" = "$server" ]; then
    pass "first resolver is $server"
  else
    fail "first resolver is ${first:-none} (want $server; renew the DHCP lease)"
  fi
  v6="$(printf '%s\n' "$resolvers" | grep ':' | paste -sd, - || true)"
  if [ -z "$v6" ]; then
    pass "no IPv6 DNS servers"
  else
    fail "IPv6 DNS servers bypass Blocky: $v6 (stop the router advertising them)"
  fi
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
