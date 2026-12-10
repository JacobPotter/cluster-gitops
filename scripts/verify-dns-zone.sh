#!/usr/bin/env bash
# Read-only public DNS checks for the Route53 zones in terraform/dns.
#
# Usage:
#   scripts/verify-dns-zone.sh [options] DOMAIN[:host,host...] [DOMAIN[:host,...]...]
#
# Each DOMAIN is checked for SOA, NS and an apex A record; every listed host
# (relative to DOMAIN) must resolve to an IPv4 address.
#
# Options:
#   -s SERVER  Query only these servers (repeatable). Default: the domain's
#              delegated nameservers plus 1.1.1.1 and 8.8.8.8.
#   -n NS      Expected nameserver (repeatable, e.g. from
#              `terraform -chdir=terraform/dns output -json primary_name_servers`).
#              The NS answer from every server must equal this set.
#   -c SERVER  Compare mode (cutover gate): every record in the -r file must
#              return the same answer from each server as from SERVER (e.g. a
#              current IONOS nameserver).
#   -r FILE    Extra records to check, one "name type" per line, name relative
#              to the first DOMAIN ("@" for the apex), "#" comments allowed.
#   -I         Skip the apex == public IP check (e.g. before DDNS is running).
#
# Examples:
#   # Before the nameserver switch: Route53 must serve the same carried-over records as IONOS.
#   scripts/verify-dns-zone.sh -I -s ns-123.awsdns-45.com -c ns1050.ui-dns.com \
#     -r ionos-records.txt webwizardssoftware.com:argo,poke-db,portfolio,pr-42.poke-db
#   # After the switch (and after the transfer):
#   scripts/verify-dns-zone.sh webwizardssoftware.com:argo,poke-db,portfolio,pr-42.poke-db jacoblpotter.me:www
set -euo pipefail

servers=()
expected_ns=()
compare_server=""
records_file=""
check_ip=true

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-2}"; }

while getopts ":s:n:c:r:Ih" opt; do
  case "$opt" in
    s) servers+=("$OPTARG") ;;
    n) expected_ns+=("${OPTARG%.}") ;;
    c) compare_server="$OPTARG" ;;
    r) records_file="$OPTARG" ;;
    I) check_ip=false ;;
    h) usage 0 ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || usage
[ -z "$records_file" ] || [ -r "$records_file" ] || { echo "cannot read $records_file" >&2; exit 2; }

command -v dig >/dev/null || { echo "dig is required" >&2; exit 2; }

failures=0
pass() { printf '  ok    %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*"; failures=$((failures + 1)); }

# Sorted short answer, trailing dots stripped; empty on NXDOMAIN/timeout.
q() { dig +short +time=3 +tries=2 "@$1" "$2" "$3" 2>/dev/null | sed 's/\.$//' | sort; }

# Last IPv4 of the A answer (after following any CNAME chain).
ipv4() { q "$1" "$2" A | grep -E '^[0-9]+(\.[0-9]+){3}$' | tail -n1 || true; }

public_ip=""
if $check_ip; then
  public_ip="$(curl -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]')" \
    || { echo "cannot read the public IP from checkip.amazonaws.com (use -I to skip)" >&2; exit 2; }
  echo "public IP: $public_ip"
fi

expected_ns_sorted=""
if [ ${#expected_ns[@]} -gt 0 ]; then
  expected_ns_sorted="$(printf '%s\n' "${expected_ns[@]}" | sort)"
fi

first_domain="${1%%:*}"

for spec in "$@"; do
  domain="${spec%%:*}"
  hosts=()
  if [ "$spec" != "$domain" ]; then
    IFS=, read -r -a hosts <<<"${spec#*:}"
  fi

  # Written for macOS bash 3.2: no mapfile, and empty arrays guarded for set -u.
  targets=(${servers[@]+"${servers[@]}"})
  if [ ${#targets[@]} -eq 0 ]; then
    while read -r ns_host; do
      [ -n "$ns_host" ] && targets+=("$ns_host")
    done < <(q 1.1.1.1 "$domain" NS)
    targets+=(1.1.1.1 8.8.8.8)
  fi

  for server in "${targets[@]}"; do
    echo "== $domain @$server"

    soa="$(q "$server" "$domain" SOA)"
    if [ -n "$soa" ]; then pass "SOA $soa"; else fail "SOA missing"; fi

    ns="$(q "$server" "$domain" NS)"
    if [ -z "$ns" ]; then
      fail "NS missing"
    elif [ -n "$expected_ns_sorted" ] && [ "$ns" != "$expected_ns_sorted" ]; then
      fail "NS $(echo "$ns" | paste -sd, -) != expected $(echo "$expected_ns_sorted" | paste -sd, -)"
    else
      pass "NS $(echo "$ns" | paste -sd, -)"
    fi

    apex_ip="$(ipv4 "$server" "$domain")"
    if [ -z "$apex_ip" ]; then
      fail "$domain A missing"
    elif $check_ip && [ "$apex_ip" != "$public_ip" ]; then
      fail "$domain A $apex_ip != public IP $public_ip"
    else
      pass "$domain A $apex_ip"
    fi

    for host in ${hosts[@]+"${hosts[@]}"}; do
      fqdn="$host.$domain"
      ip="$(ipv4 "$server" "$fqdn")"
      if [ -z "$ip" ]; then
        fail "$fqdn does not resolve"
      elif [ -n "$apex_ip" ] && [ "$ip" != "$apex_ip" ]; then
        fail "$fqdn -> $ip, apex is $apex_ip"
      else
        pass "$fqdn -> $ip"
      fi
    done

    if [ -n "$records_file" ] && [ "$domain" = "$first_domain" ]; then
      while read -r name type _; do
        case "$name" in ''|'#'*) continue ;; esac
        if [ "$name" = "@" ]; then fqdn="$domain"; else fqdn="$name.$domain"; fi
        got="$(q "$server" "$fqdn" "$type")"
        if [ -z "$got" ]; then
          fail "$type $fqdn missing"
        elif [ -n "$compare_server" ]; then
          want="$(q "$compare_server" "$fqdn" "$type")"
          if [ "$got" = "$want" ]; then
            pass "$type $fqdn matches @$compare_server"
          else
            fail "$type $fqdn: [$(echo "$got" | paste -sd'|' -)] != @$compare_server [$(echo "$want" | paste -sd'|' -)]"
          fi
        else
          pass "$type $fqdn $(echo "$got" | paste -sd'|' -)"
        fi
      done <"$records_file"
    fi
  done
done

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
