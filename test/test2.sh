#!/bin/bash
set -euo pipefail

# Async, non-blocking stress test using curl's native multi-interface (--parallel).
# Unlike test.sh (where each background subshell blocks sequentially on every curl),
# this script dispatches all requests asynchronously up to CONCURRENCY in-flight
# requests, interleaving endpoints so slow routes (/rsysinfo) do not stall fast ones.
#
# Usage (from local or remote VM):
#   ./test/test2.sh
#   API_URL=http://10.97.0.10:8080 NUM_REQUESTS=200 CONCURRENCY=100 ./test/test2.sh

API_URL="${API_URL:-http://localhost:8080}"
USERNAME="${USERNAME:-mcordova}"
PASSWORD="${PASSWORD:-basica}"
NUM_REQUESTS="${NUM_REQUESTS:-200}"
CONCURRENCY="${CONCURRENCY:-100}"

# Extract TELEMETRY_API_KEY from bin/apiserver.env if not already provided in env
if [ -z "${TELEMETRY_API_KEY:-}" ]; then
    if [ -f "bin/apiserver.env" ]; then
        TELEMETRY_API_KEY=$(grep '^TELEMETRY_API_KEY=' bin/apiserver.env | cut -d '=' -f2 | tr -d '\r')
    else
        echo "Error: TELEMETRY_API_KEY not set and bin/apiserver.env not found." >&2
        exit 1
    fi
fi

echo "Target API: $API_URL"
echo "Attempting to login with username: $USERNAME"

LOGIN_RESPONSE=$(curl -ksS -X POST "$API_URL/login" \
    -H "Content-Type: application/json" \
    -d "{\"username\": \"$USERNAME\", \"password\": \"$PASSWORD\"}")

TOKEN=$(echo "$LOGIN_RESPONSE" | jq -r '.token')

if [ "$TOKEN" == "null" ] || [ -z "$TOKEN" ]; then
    echo "Login failed. Response was:"
    echo "$LOGIN_RESPONSE"
    exit 1
fi

echo "Login successful! Token: ${TOKEN:0:20}..."

# Build curl --config file with all requests (23 endpoints x NUM_REQUESTS)
CFG_FILE=$(mktemp /tmp/apiserver_test2_XXXXXX.cfg)
OUT_FILE=$(mktemp /tmp/apiserver_test2_XXXXXX.out)
trap 'rm -f "$CFG_FILE" "$OUT_FILE"' EXIT

emit_get() {
    local path="$1"
    local auth="${2:-}"
    printf 'url = "%s%s"\n' "$API_URL" "$path"
    printf 'insecure\n'
    printf 'request = "GET"\n'
    if [ -n "$auth" ]; then
        printf 'header = "Authorization: Bearer %s"\n' "$auth"
    fi
    printf 'output = "/dev/null"\n'
    printf 'write-out = "%%{http_code} %s\\n"\n' "$path"
    printf 'next\n'
}

emit_post() {
    local path="$1"
    local auth="$2"
    local escaped_body="$3"
    printf 'url = "%s%s"\n' "$API_URL" "$path"
    printf 'insecure\n'
    printf 'request = "POST"\n'
    printf 'header = "Content-Type: application/json"\n'
    printf 'header = "Authorization: Bearer %s"\n' "$auth"
    printf 'data = "%s"\n' "$escaped_body"
    printf 'output = "/dev/null"\n'
    printf 'write-out = "%%{http_code} %s\\n"\n' "$path"
    printf 'next\n'
}

emit_endpoint() {
    local idx="$1"
    case "$idx" in
        0)  emit_get  "/ping" "" ;;
        1)  emit_get  "/version" "$TELEMETRY_API_KEY" ;;
        2)  emit_get  "/sysinfo" "$TELEMETRY_API_KEY" ;;
        3)  emit_get  "/rsysinfo" "$TOKEN" ;;
        4)  emit_post "/rcustomer" "$TOKEN" '{\"id\": \"ALFKI\"}' ;;
        5)  emit_post "/customer" "$TOKEN" '{\"id\": \"ALFKI\"}' ;;
        6)  emit_post "/customer" "$TOKEN" '{\"id\": \"ERNSH\"}' ;;
        7)  emit_post "/customer" "$TOKEN" '{\"id\": \"BERGS\"}' ;;
        8)  emit_post "/customer" "$TOKEN" '{\"id\": \"QUICK\"}' ;;
        9)  emit_post "/sales" "$TOKEN" '{\"start_date\": \"1994-01-01\", \"end_date\": \"1996-12-31\"}' ;;
        10) emit_post "/employee" "$TOKEN" '{\"id\": 9}' ;;
        11) emit_post "/employee" "$TOKEN" '{\"id\": 4}' ;;
        12) emit_post "/employee" "$TOKEN" '{\"id\": 6}' ;;
        13) emit_post "/employee" "$TOKEN" '{\"id\": 1}' ;;
        14) emit_post "/prodget" "$TOKEN" '{\"id\": 26}' ;;
        15) emit_post "/customers" "$TOKEN" '{\"filter\": \"f\"}' ;;
        16) emit_post "/customers" "$TOKEN" '{\"filter\": \"s\"}' ;;
        17) emit_post "/customers" "$TOKEN" '{\"filter\": \"a\"}' ;;
        18) emit_get  "/shippers" "$TOKEN" ;;
        19) emit_get  "/products" "$TOKEN" ;;
        20) emit_get  "/uuid" "" ;;
        21) emit_get  "/getqr" "$TOKEN" ;;
        22) emit_get  "/metrics" "$TELEMETRY_API_KEY" ;;
    esac
}

NUM_ENDPOINTS=23
TOTAL_REQUESTS=$((NUM_REQUESTS * NUM_ENDPOINTS))

echo "Generating $TOTAL_REQUESTS async requests ($NUM_REQUESTS batches x $NUM_ENDPOINTS endpoints, concurrency=$CONCURRENCY)..."

{
    for ((i = 0; i < NUM_REQUESTS; i++)); do
        # Rotate starting endpoint per batch to avoid lock-step thundering herds
        offset=$((i % NUM_ENDPOINTS))
        for ((j = 0; j < NUM_ENDPOINTS; j++)); do
            emit_endpoint $(((j + offset) % NUM_ENDPOINTS))
        done
    done
} > "$CFG_FILE"

# Remove the trailing 'next' line so curl doesn't see an empty trailing request
sed -i '$d' "$CFG_FILE"

echo "Dispatching $TOTAL_REQUESTS requests asynchronously..."
START_NS=$(date +%s%N)

curl -sS --parallel --parallel-immediate --parallel-max "$CONCURRENCY" -K "$CFG_FILE" > "$OUT_FILE"

END_NS=$(date +%s%N)
ELAPSED_MS=$(( (END_NS - START_NS) / 1000000 ))
if [ "$ELAPSED_MS" -le 0 ]; then ELAPSED_MS=1; fi
RPS=$(( (TOTAL_REQUESTS * 1000) / ELAPSED_MS ))

echo "Async stress test finished in ${ELAPSED_MS} ms (~${RPS} req/s)!"
echo "HTTP status code summary:"
awk '{counts[$1]++} END {for (c in counts) printf "  HTTP %s: %d\n", c, counts[c]}' "$OUT_FILE" | sort
