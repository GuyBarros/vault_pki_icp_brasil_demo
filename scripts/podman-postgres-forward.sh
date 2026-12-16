# shellcheck shell=bash
# Sourced by podman-lab.sh and podman-teardown.sh, which set $root. Manages the
# kubectl port-forward used when LAB_POSTGRES_CONTEXT is set.

postgres_forward_pid="$root/deploy/podman/.postgres-port-forward.pid"
postgres_forward_log="$root/deploy/podman/.postgres-port-forward.log"

stop_postgres_forward() {
  local pid
  if [[ -f "$postgres_forward_pid" ]]; then
    pid="$(cat "$postgres_forward_pid")"
    # The pid may have been reused since the forward ended.
    if [[ "$(ps -o command= -p "$pid" 2>/dev/null)" == *port-forward* ]]; then
      kill "$pid" || true
    fi
    rm -f "$postgres_forward_pid" "$postgres_forward_log"
  fi
}

# start_postgres_forward <local port> <workload> <kubectl command...>
start_postgres_forward() {
  local port="$1" workload="$2"
  shift 2
  nohup "$@" port-forward --address 127.0.0.1 "$workload" "${port}:5432" \
    >"$postgres_forward_log" 2>&1 </dev/null &
  echo $! >"$postgres_forward_pid"
  for _ in $(seq 1 20); do
    if grep -q "^Forwarding from" "$postgres_forward_log"; then
      return 0
    fi
    if ! kill -0 "$(cat "$postgres_forward_pid")" 2>/dev/null; then
      break
    fi
    sleep 1
  done
  echo "The PostgreSQL port-forward on 127.0.0.1:${port} did not start:" >&2
  cat "$postgres_forward_log" >&2
  stop_postgres_forward
  return 1
}
