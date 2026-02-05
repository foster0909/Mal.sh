#!/usr/bin/env bash
set -euo pipefail

# malcap.sh — catch malware traffic without nuking the internet

APP_NAME="malcap"
OUTDIR="${XDG_STATE_HOME:-$HOME/.local/state}/${APP_NAME}"
STATE_DIR="$OUTDIR/.state"
PIDFILE="$STATE_DIR/pids.env"

VM_IP=""
IFACE="vboxnet0"
BPF=""
LABEL=""

DNS_ENABLED=0
HOST_IP=""
FAKEIP=""
DNSCHEF_CMD="dnschef"
DNS_PORT="53"

mkdir -p "$OUTDIR" "$STATE_DIR"

die() { echo "[!] $*" >&2; exit 1; }
info() { echo "[*] $*"; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "Missing dependency: $1"
}

sudo_check() {
  sudo -n true 2>/dev/null || die "sudo needed. Run sudo -v first."
}

usage() {
  cat <<EOF
malcap.sh start --vm-ip <IP> [options]
malcap.sh stop
malcap.sh status

Options:
  --vm-ip IP        target VM IP (required)
  --iface IFACE     capture interface (default: vboxnet0)
  --dnschef         enable DNS sinkhole (optional chaos)
  --host-ip IP      host IP for DNSChef
  --fakeip IP       fake DNS response IP
  --name LABEL      filename prefix
EOF
}

status() {
  [[ -f "$PIDFILE" ]] || { echo "status: stopped"; exit 0; }
  # shellcheck disable=SC1090
  source "$PIDFILE"
  echo "pcap:    $PCAP"
  echo "dnslog:  ${DNSLOG:-none}"
  echo "tcpdump: $TCPDUMP_PID"
  echo "dnschef: ${DNSCHEF_PID:-none}"
}

stop() {
  [[ -f "$PIDFILE" ]] || { info "Not running."; exit 0; }
  sudo_check
  # shellcheck disable=SC1090
  source "$PIDFILE"

  info "Killing tcpdump first (be gentle)"
  sudo kill "$TCPDUMP_PID" 2>/dev/null || true
  wait "$TCPDUMP_PID" 2>/dev/null || true

  if [[ -n "${DNSCHEF_PID:-}" ]]; then
    info "Stopping dnschef (RIP fake DNS)"
    sudo kill "$DNSCHEF_PID" 2>/dev/null || true
    wait "$DNSCHEF_PID" 2>/dev/null || true
  fi

  rm -f "$PIDFILE"
  info "Stopped. Files are safe."
}

start() {
  [[ -f "$PIDFILE" ]] && die "Already running. Stop it first."
  [[ -n "$VM_IP" ]] || die "--vm-ip is required"

  need tcpdump
  sudo_check

  if [[ "$DNS_ENABLED" -eq 1 ]]; then
    need "$DNSCHEF_CMD"
    [[ -n "$HOST_IP" ]] || die "--host-ip required for dnschef"
    [[ -n "$FAKEIP" ]] || FAKEIP="$HOST_IP"
  fi

  TS="$(date +%Y%m%d_%H%M%S)"
  LABEL="${LABEL:-$TS}"
  PCAP="$OUTDIR/${LABEL}_${VM_IP}.pcap"
  DNSLOG="$OUTDIR/${LABEL}_dnschef.log"

  BPF="${BPF:-host $VM_IP}"

  if [[ "$DNS_ENABLED" -eq 1 ]]; then
    info "Starting DNSChef (pretending to be the internet)"
    sudo "$DNSCHEF_CMD" \
      --interface "$HOST_IP" \
      --fakeip "$FAKEIP" \
      --port "$DNS_PORT" \
      2>&1 | tee "$DNSLOG" >/dev/null &
    DNSCHEF_PID=$!
  fi

  info "Starting tcpdump (packets go brrr)"
  sudo tcpdump -i "$IFACE" -nn -w "$PCAP" "$BPF" >/dev/null 2>&1 &
  TCPDUMP_PID=$!

  {
    echo "TCPDUMP_PID=$TCPDUMP_PID"
    echo "DNSCHEF_PID=${DNSCHEF_PID:-}"
    echo "PCAP=$PCAP"
    echo "DNSLOG=${DNSLOG:-}"
  } > "$PIDFILE"

  info "Running."
  echo "  PCAP:   $PCAP"
  [[ "$DNS_ENABLED" -eq 1 ]] && echo "  DNSLOG: $DNSLOG"
}

cmd="${1:-help}"
shift || true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --vm-ip) VM_IP="$2"; shift 2 ;;
    --iface) IFACE="$2"; shift 2 ;;
    --dnschef) DNS_ENABLED=1; shift ;;
    --host-ip) HOST_IP="$2"; shift 2 ;;
    --fakeip) FAKEIP="$2"; shift 2 ;;
    --name) LABEL="$2"; shift 2 ;;
    -h|--help) cmd="help"; shift ;;
    *) die "Unknown arg: $1" ;;
  esac
done

case "$cmd" in
  start) start ;;
  stop) stop ;;
  status) status ;;
  help|*) usage ;;
esac
