#!/usr/bin/env bash
# Checks the MCP and OAuth discovery endpoints on a running site. Sends no
# credentials: every request is unauthenticated, so the expected answers are
# the refusals and the public metadata.
#
#   deploy/connect-market/server/script/mcp-smoke.sh [origin]
#
# Prints ok or FAIL per check and exits 1 when any check fails.
set -uo pipefail

origin="${1:-https://market.cnt.me}"
origin="${origin%/}"
failures=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

report() {
  local name="$1" problem="$2"
  if [[ -z "$problem" ]]; then
    echo "ok    $name"
  else
    echo "FAIL  $name: $problem"
    failures=$((failures + 1))
  fi
}

# request <method> <path> writes headers to $work/headers and the body to $work/body, and prints the status.
request() {
  local method="$1" path="$2"
  local args=(-s -X "$method" -D "$work/headers" -o "$work/body" -w '%{http_code}')
  if [[ "$method" == POST ]]; then
    args+=(-H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream'
      --data '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
  fi
  curl "${args[@]}" "$origin$path" 2>/dev/null || echo 000
}

# check <name> <method> <path> <expected status> [header regex] [body regex]
check() {
  local name="$1" method="$2" path="$3" want="$4" header_re="${5:-}" body_re="${6:-}"
  local status
  rm -f "$work/headers" "$work/body"
  status="$(request "$method" "$path")"

  if [[ "$status" != "$want" ]]; then
    report "$name" "status $status, expected $want"
  elif [[ -n "$header_re" ]] && ! grep -qiE "$header_re" "$work/headers"; then
    report "$name" "header does not match $header_re"
  elif [[ -n "$body_re" ]] && ! grep -qE "$body_re" "$work/body"; then
    report "$name" "body does not match $body_re"
  else
    report "$name" ""
  fi

  if [[ -f "$work/body" ]] && grep -qi spreecommerce "$work/body"; then
    report "no spreecommerce text in $path" "found spreecommerce"
  else
    report "no spreecommerce text in $path" ""
  fi
}

check "admin MCP refuses without a token" POST /api/v3/admin/mcp 401 'WWW-Authenticate:.*protected-resource/admin'
check "store MCP refuses without a token" POST /api/v3/store/mcp 401 'WWW-Authenticate:.*oauth-protected-resource/api/v3/store/mcp'
check "seller MCP refuses without a key" POST /api/v3/seller/mcp 401
check "admin protected-resource metadata" GET /api/v3/oauth/protected-resource/admin 200
check "store metadata at the address MCP clients are sent to" GET /.well-known/oauth-protected-resource/api/v3/store/mcp 200 '' '"shop"'
check "store protected-resource metadata lists shop" GET /api/v3/oauth/protected-resource/store 200 '' '"shop"'
check "authorization server metadata" GET /.well-known/oauth-authorization-server 200

exit $(( failures > 0 ? 1 : 0 ))
