#!/bin/sh
HOST="api.nordvpn.com"
BASE="https://${HOST}/v1/servers"
MERGED_RECO="/tmp/nordvpn-reco-merged.json"
MERGED_PROBE="/tmp/nordvpn-probe-merged.json"

# Extract all NordVPN hostnames currently configured in GL.iNet's wireguard UCI
GL_HOSTS_JSON=$(uci show wireguard 2>/dev/null | awk -F"'" '/\.name=.*\.nordvpn\.com/ {print $2}' | jq -R -s -c 'split("\n") | map(select(length > 0))')
[ -z "$GL_HOSTS_JSON" ] || [ "$GL_HOSTS_JSON" = "[]" ] && return 0

CLEAN_CITIES=$(printf '%s' "$CITIES" | sed 's/[[:space:]]*,[[:space:]]*/,/g;s/^[[:space:]]*//;s/[[:space:]]*$//')
Q="filters%5Bcountry_id%5D=${COUNTRY_ID:-228}&filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&limit=5000"
RAW_JSON=$(curl -g -fsS --max-time 25 "${BASE}?${Q}" 2>/dev/null)
[ -z "$RAW_JSON" ] && return 0

FILTERED=$(printf '%s' "$RAW_JSON" | jq -c --arg cities "$CLEAN_CITIES" --argjson uci_hosts "$GL_HOSTS_JSON" '
  ($cities | split(",") | map(ascii_downcase) | map(select(length > 0))) as $allowed_cities |
  map(
    select(.status == "online") |
    select(.hostname as $h | $uci_hosts | index($h)) |
    if ($allowed_cities | length) > 0 then
      select(((.locations | first | .country.city.name) // "" | ascii_downcase) as $c | $allowed_cities | any(. == $c))
    else
      .
    end
  ) | sort_by(.load)
' 2>/dev/null)

COUNT=$(printf '%s' "$FILTERED" | jq 'length' 2>/dev/null)
if [ -n "$FILTERED" ] && [ "${COUNT:-0}" -gt 0 ]; then
    printf '%s' "$FILTERED" | jq -c 'to_entries | map(select(.key < 20) | .value)' > "$MERGED_RECO"
    printf '%s' "$FILTERED" > "$MERGED_PROBE"
    API_URL="file://$MERGED_RECO"
    PROBE_URL="file://$MERGED_PROBE"
fi
