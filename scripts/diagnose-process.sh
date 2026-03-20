#!/usr/bin/env bash

set -u

BASE_URL="${HB_BASE_URL:-http://localhost:8734}"

if [ "$#" -eq 0 ]; then
  PIDS=(
    "7lKyXPtsnJBVCcoz9QFpU2ZKbJD_wUKdxmzz7Rs9e-k"
    "Fm-ds90GXxvYR3zWZLWvFAXbloBqNlPYuJGXZkOXZG4"
  )
else
  PIDS=("$@")
fi

if command -v jq >/dev/null 2>&1; then
  HAVE_JQ=1
else
  HAVE_JQ=0
fi

host_port_from_base_url() {
  local base_url="$1"
  local host_port
  host_port="${base_url#http://}"
  host_port="${host_port#https://}"
  host_port="${host_port%%/*}"
  printf '%s\n' "$host_port"
}

HOST_PORT="$(host_port_from_base_url "$BASE_URL")"

print_header() {
  printf '\n== %s ==\n' "$1"
}

print_subheader() {
  printf '\n-- %s --\n' "$1"
}

run_cmd() {
  local label="$1"
  shift
  print_subheader "$label"
  printf '+'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

curl_http() {
  local url="$1"
  shift
  curl -i -sS "$@" "$url"
}

curl_body() {
  local url="$1"
  shift
  curl -sS "$@" "$url"
}

pretty_body() {
  if [ "$HAVE_JQ" -eq 1 ]; then
    jq . 2>/dev/null || cat
  else
    cat
  fi
}

diagnose_meta() {
  print_header "Node Health"

  run_cmd "Listener Check" lsof -nP -iTCP:"${HOST_PORT##*:}" -sTCP:LISTEN
  run_cmd "Meta Info" curl_http "${BASE_URL}/~meta@1.0/info"
  run_cmd "Meta Address" curl_http "${BASE_URL}/~meta@1.0/info/address"
}

diagnose_process() {
  local pid="$1"

  print_header "Process ${pid}"

  run_cmd "Raw Process Message" curl_http "${BASE_URL}/${pid}"

  run_cmd "Process Init" \
    curl_http "${BASE_URL}/${pid}~process@1.0/init"

  run_cmd "Current Slot" \
    curl_http "${BASE_URL}/${pid}~process@1.0/slot/current"

  run_cmd "Scheduler Slot" \
    curl_http "${BASE_URL}/${pid}~process@1.0/slot"

  run_cmd "Schedule" \
    curl_http "${BASE_URL}/${pid}~process@1.0/schedule"

  run_cmd "Compute Latest" \
    curl_http "${BASE_URL}/${pid}~process@1.0/compute"

  run_cmd "Now" \
    curl_http "${BASE_URL}/${pid}~process@1.0/now"

  run_cmd "Action=Info Dryrun" \
    curl_http "${BASE_URL}/${pid}~process@1.0/as=execution/compute&Action=Info" \
      -X POST

  print_subheader "Process scheduler-device"
  printf '+ %q %q\n' curl "${BASE_URL}/${pid}/scheduler-device"
  curl_body "${BASE_URL}/${pid}/scheduler-device" | pretty_body

  print_subheader "Process scheduler-location"
  printf '+ %q %q\n' curl "${BASE_URL}/${pid}/scheduler-location"
  curl_body "${BASE_URL}/${pid}/scheduler-location" | pretty_body

  print_subheader "Process execution-device"
  printf '+ %q %q\n' curl "${BASE_URL}/${pid}/execution-device"
  curl_body "${BASE_URL}/${pid}/execution-device" | pretty_body

  print_subheader "Process authority"
  printf '+ %q %q\n' curl "${BASE_URL}/${pid}/authority"
  curl_body "${BASE_URL}/${pid}/authority" | pretty_body

  print_subheader "Process process/variant"
  printf '+ %q %q\n' curl "${BASE_URL}/${pid}/process/variant"
  curl_body "${BASE_URL}/${pid}/process/variant" | pretty_body
}

print_header "HyperBEAM Process Diagnostic"
printf 'Base URL: %s\n' "$BASE_URL"
printf 'Quoted URLs are used so zsh does not expand ~process@1.0 paths.\n'

diagnose_meta

for pid in "${PIDS[@]}"; do
  diagnose_process "$pid"
done

print_header "Suggested Re-hydration Commands"
cat <<EOF
For a process that is merely cold, these are the next commands to try:

curl -i -sS '${BASE_URL}/<PROCESS_ID>~process@1.0/init'
curl -i -sS '${BASE_URL}/<PROCESS_ID>~process@1.0/slot/current'
curl -i -sS '${BASE_URL}/<PROCESS_ID>~process@1.0/compute'
curl -i -sS -X POST '${BASE_URL}/<PROCESS_ID>~process@1.0/as=execution/compute&Action=Info'

If these are legacy AO/AOS processes and init fails, restart with:
HB_PORT=${HOST_PORT##*:} HB_PRINT=genesis_wasm,compute,compute_short,snapshot,ao_core rebar3 as genesis_wasm shell
EOF

print_header "Expected Good Log Lines"
cat <<'EOF'
not_initialized
no_checkpoint_found
init_called
found_state_checkpoint
computed_slot
snapshot_generated
serving_latest_cached_state
genesis_wasm_started
compute_lite_res
EOF

print_header "Expected Bad Log Lines"
cat <<'EOF'
Genesis-wasm server not running
HyperBEAM was not compiled with genesis-wasm@1.0 on this node.
error_getting_assignment
Received assignment slot does not match expected slot
Unprocessable slot value received in assignment
process_not_verified
process_has_no_signers
genesis_wasm_compute_error
EOF
