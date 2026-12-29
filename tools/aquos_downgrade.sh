#!/bin/bash
# AQUOS 4S-C00AS1 firmware downgrade tool (135 -> 134) with upgrade pinning.
# Run on TV server (tvserver) as user tvserver (sudo is used for the pin service).
set -uo pipefail

AQUOS="192.168.1.18"
TVIP="192.168.1.80"
WORK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WWW="$WORK/www"
TARGET_MD5="4d5714dbab09648a7e724da54b284bdf"
TARGET_VER_HEX="08 01 01 34 48 44 33 30"
CURRENT_MD5="faa5f55cb58df01266b954e005f369ee"
PIN_SERVICE="aquos-fw-pin.service"
TS="$(date +%Y%m%d-%H%M%S)"

log()  { echo "[$(date '+%H:%M:%S')] $*"; }
fail() { echo "[$(date '+%H:%M:%S')] ERROR: $*" >&2; exit 1; }

aq_raw() {
  local cmds="$1" t="${2:-15}"
  printf '%s\nexit\n' "$cmds" | timeout "$t" nc "$AQUOS" 2323 2>/dev/null | tr -d '\r'
}

aq_run() {
  local cmd="$1" t="${2:-20}"
  aq_raw "echo __BEGIN__; $cmd; echo __END__" "$t" | awk '$0=="__BEGIN__"{f=1;next} $0=="__END__"{f=0} f'
}

aq_put_text() {
  local content="$1" dst="$2"
  local b64
  b64="$(printf '%s' "$content" | base64 -w0)"
  aq_raw "echo $b64 | base64 -d > $dst" 20 >/dev/null
}

aq_get_text() {
  local path="$1"
  aq_raw "base64 $path" 20 | grep -E '^[A-Za-z0-9+/=]+$' | grep -v '^base64$' | grep -v '^exit$' | base64 -d 2>/dev/null
}

aq_port_open() {
  timeout 2 bash -c "echo > /dev/tcp/$AQUOS/2323" 2>/dev/null
}

wait_aq_up() {
  local limit="${1:-300}" start
  start=$(date +%s)
  while (( $(date +%s) - start < limit )); do
    if aq_port_open; then
      if aq_run "md5sum /usr/bin/abs" 10 | grep -qE '^[0-9a-f]{32}'; then
        return 0
      fi
    fi
    sleep 3
  done
  return 1
}

wait_aq_down() {
  local limit="${1:-60}" start
  start=$(date +%s)
  while (( $(date +%s) - start < limit )); do
    if ! aq_port_open; then return 0; fi
    sleep 1
  done
  return 1
}

get_abs_md5() {
  aq_run "md5sum /usr/bin/abs" 10 | awk '/^[0-9a-f]{32}/{print $1; exit}'
}

get_verinfo_hex() {
  aq_run "hexdump -C /etc/verinfo.dat" 10 | sed -n 's/^[0-9a-f]*  \(.*\)  |.*/\1/p' | tr -s ' ' | tr '\n' ' '
}

get_resolv() {
  aq_run "cat /tmp/resolv.conf" 10
}

ensure_files() {
  mkdir -p "$WORK" "$WWW/support/av/dvd/net_dl_up" "$WWW/restricted/support/bd/net_dl_up"
  if [ ! -s "$WORK/z134/HD30_134.RVP" ] || [ ! -s "$WORK/z134/HD30.SIG" ]; then
    log "Downloading HD30_BS1909122.zip from SHARP..."
    curl -sL -m 300 -o "$WORK/HD30_BS1909122.zip" "https://jp.sharp/restricted/support/bd/usb_ud_data/HD30_BS1909122.zip" || fail "download 134 zip"
    mkdir -p "$WORK/z134"
    unzip -o -q "$WORK/HD30_BS1909122.zip" -d "$WORK/z134" || fail "unzip 134"
  fi
  if [ ! -s "$WORK/z135/HD30_135.RVP" ] || [ ! -s "$WORK/z135/HD30.SIG" ]; then
    log "Downloading HD30_BS2610010.zip from SHARP..."
    curl -sL -m 300 -o "$WORK/HD30_BS2610010.zip" "https://jp.sharp/restricted/support/bd/usb_ud_data/HD30_BS2610010.zip" || fail "download 135 zip"
    mkdir -p "$WORK/z135"
    unzip -o -q "$WORK/HD30_BS2610010.zip" -d "$WORK/z135" || fail "unzip 135"
  fi
  if [ ! -s "$WORK/HD30_134.XML" ]; then
    python3 - "$WORK" <<'PY' || fail "generate 134 XML"
import sys
from pathlib import Path
w=Path(sys.argv[1])
plain=(w/'dl_info.txt').read_bytes()
cipher=(w/'HD30.XML').read_bytes()
key=bytes(a^b for a,b in zip(plain,cipher))[:32]
xml=(plain.replace(b'BS2610010',b'BS1909122')
          .replace(b'<Version>0135</Version>',b'<Version>0134</Version>')
          .replace(b'HD30_135.RVP',b'HD30_134.RVP')
          .replace(b'<FileSize>71190448</FileSize>',b'<FileSize>71190400</FileSize>'))
assert len(xml)==len(plain)
enc=bytes(a^b for a,b in zip(xml,(key*((len(xml)+31)//32))[:len(xml)]))
(w/'HD30_134.XML').write_bytes(enc)
PY
  fi
  cp -f "$WORK/HD30_134.XML" "$WWW/support/av/dvd/net_dl_up/HD30.XML"
  cp -f "$WORK/z134/HD30_134.RVP" "$WWW/restricted/support/bd/net_dl_up/HD30_134.RVP"
  cp -f "$WORK/z134/HD30.SIG" "$WWW/support/av/dvd/net_dl_up/HD30.SIG"
  [ -s "$WORK/send_netdl_nostdlib" ] || fail "send_netdl_nostdlib missing"
  cp -f "$WORK/send_netdl_nostdlib" "$WWW/send_netdl_nostdlib"
}

install_pin_service() {
  log "Installing/starting $PIN_SERVICE ..."
  sudo tee /etc/systemd/system/$PIN_SERVICE >/dev/null <<EOF
[Unit]
Description=AQUOS firmware pin (DNS+HTTP for HD30 134)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 $WORK/aquos_fw_pin.py
Restart=always
RestartSec=3
User=root

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable --now $PIN_SERVICE >/dev/null 2>&1 || sudo systemctl restart $PIN_SERVICE
  sleep 1
  sudo systemctl is-active --quiet $PIN_SERVICE || fail "pin service not active"
  sudo ss -lntp | grep -q ':80 ' || fail "HTTP port 80 not listening"
  sudo ss -lunp | grep -q '192.168.1.80:53' || fail "DNS port 53 not listening"
}

stop_pin_service() {
  sudo systemctl disable --now $PIN_SERVICE >/dev/null 2>&1 || true
}

make_static_conf() {
  local cur="$1"
  python3 - "$cur" <<'PY'
import sys
cur=sys.argv[1]
vals={
 'ipaddr':'192.168.1.18',
 'default_gw':'192.168.1.254',
 'netmask':'255.255.255.0',
 'protocol':'static',
 'dns1':'192.168.1.80',
 'dns2':'192.168.1.254',
 'dns3':'0.0.0.0',
}
lines=cur.splitlines()
out=[]
seen=set()
for line in lines:
    if '=' in line:
        k=line.split('=',1)[0]
        if k in vals:
            out.append(f'{k}={vals[k]}')
            seen.add(k)
            continue
    out.append(line)
for k,v in vals.items():
    if k not in seen:
        out.append(f'{k}={v}')
print('\n'.join(out))
PY
}

wait_mkra() {
  local limit="${1:-300}" start
  start=$(date +%s)
  while (( $(date +%s) - start < limit )); do
    if curl -s -m 3 "http://$AQUOS:40772/api/status" | grep -q '"mkra"'; then
      return 0
    fi
    sleep 3
  done
  return 1
}

cmd_status() {
  echo "== AQUOS =="
  aq_run "md5sum /usr/bin/abs; cat /tmp/resolv.conf; cat /proc/uptime" 10
  echo "== verinfo =="
  get_verinfo_hex
  echo "== mkra =="
  curl -s -m 3 "http://$AQUOS:40772/api/status" | head -c 400; echo
  echo "== 40983 =="
  curl -s -m 3 "http://127.0.0.1:40983/health" | head -c 400; echo
  echo "== pin service =="
  sudo systemctl is-active $PIN_SERVICE 2>/dev/null || true
}

cmd_rollback() {
  log "Rolling back AQUOS network config to DHCP..."
  local bak
  bak="$(ls -1t "$WORK"/lan_settings.conf.before-* 2>/dev/null | head -n1 || true)"
  [ -n "$bak" ] || fail "no lan_settings.conf backup found"
  aq_put_text "$(cat "$bak")" "/mmc/net_conf/lan_settings.conf"
  stop_pin_service
  aq_raw "sync; reboot" 5 >/dev/null || true
  wait_aq_down 60 || true
  wait_aq_up 300 || fail "AQUOS did not come back after rollback reboot"
  log "Rollback complete (network config restored)."
  cmd_status
}

cmd_restore_135() {
  log "Switching pin server to 135 and rebooting AQUOS..."
  cp -f "$WORK/HD30.XML" "$WWW/support/av/dvd/net_dl_up/HD30.XML"
  cp -f "$WORK/z135/HD30_135.RVP" "$WWW/restricted/support/bd/net_dl_up/HD30_135.RVP"
  cp -f "$WORK/z135/HD30.SIG" "$WWW/support/av/dvd/net_dl_up/HD30.SIG"
  install_pin_service
  aq_raw "sync; reboot" 5 >/dev/null || true
  wait_aq_down 60 || true
  wait_aq_up 300 || fail "AQUOS did not come back"
  local start; start=$(date +%s)
  while (( $(date +%s) - start < 900 )); do
    local md5; md5="$(get_abs_md5 || true)"
    if [ "$md5" = "$CURRENT_MD5" ]; then
      log "Restored to 135 ($md5)."
      cmd_status
      return 0
    fi
    sleep 5
  done
  fail "135 restore timed out"
}

cmd_downgrade() {
  ensure_files
  log "Checking AQUOS..."
  aq_port_open || fail "AQUOS telnet not reachable"
  local md5; md5="$(get_abs_md5 || true)"
  log "Current /usr/bin/abs md5: ${md5:-unknown}"
  if [ "$md5" = "$TARGET_MD5" ]; then
    log "Already on 134. Ensuring pin service and static DNS..."
    install_pin_service
    cmd_status
    return 0
  fi
  [ "$md5" = "$CURRENT_MD5" ] || log "WARNING: unexpected current md5 ($md5); continuing"

  log "Backing up AQUOS lan_settings.conf..."
  local cur; cur="$(aq_get_text /mmc/net_conf/lan_settings.conf)"
  [ -n "$cur" ] || fail "could not read lan_settings.conf"
  printf '%s\n' "$cur" > "$WORK/lan_settings.conf.before-$TS"
  aq_raw "cp /mmc/net_conf/lan_settings.conf /mmc/net_conf/lan_settings.conf.bak-$TS" 10 >/dev/null

  install_pin_service

  log "Writing static DNS config (DNS=$TVIP, fallback=192.168.1.254)..."
  local newconf; newconf="$(make_static_conf "$cur")"
  printf '%s\n' "$newconf" > "$WORK/lan_settings.conf.static-$TS"
  aq_put_text "$newconf" "/mmc/net_conf/lan_settings.conf"
  log "AQUOS lan_settings.conf now:"
  aq_run "cat /mmc/net_conf/lan_settings.conf" 10

  log "Rebooting AQUOS to trigger boot-time network update check..."
  aq_raw "sync; reboot" 5 >/dev/null || true
  wait_aq_down 60 || true
  wait_aq_up 300 || fail "AQUOS did not come back after reboot"

  log "Checking /tmp/dl_info.txt after boot..."
  local dlinfo; dlinfo="$(aq_run "cat /tmp/dl_info.txt" 10 || true)"
  printf '%s\n' "$dlinfo" | head -n 20
  if printf '%s' "$dlinfo" | grep -q 'HD30_134.RVP'; then
    log "AQUOS recognized 134 update XML."
  else
    log "WARNING: /tmp/dl_info.txt does not mention HD30_134.RVP yet."
  fi

  log "Triggering NetDL update message (0x1016f) on AQUOS..."
  aq_raw "wget -q -T 5 -O /tmp/mt/send_netdl http://$TVIP/send_netdl_nostdlib; chmod +x /tmp/mt/send_netdl; /tmp/mt/send_netdl" 20 >/dev/null || true
  sleep 15

  log "Waiting for firmware downgrade to 134 (up to 15 min)..."
  local start; start=$(date +%s)
  local ok=0
  while (( $(date +%s) - start < 900 )); do
    local m; m="$(get_abs_md5 || true)"
    if [ "$m" = "$TARGET_MD5" ]; then
      log "Detected /usr/bin/abs md5 = $TARGET_MD5 (134)."
      ok=1
      break
    fi
    sleep 5
  done
  [ "$ok" = "1" ] || fail "downgrade timed out (still not 134). Check: journalctl -u $PIN_SERVICE; AQUOS /tmp/dl_info.txt"

  log "Waiting for AQUOS to finish booting after update..."
  sleep 5
  wait_aq_up 300 || fail "AQUOS telnet not back after update"
  wait_aq_down 30 || true
  wait_aq_up 300 || fail "AQUOS telnet not back after final reboot"

  log "Verifying version and DNS pin..."
  local vhex; vhex="$(get_verinfo_hex)"
  echo "verinfo: $vhex"
  printf '%s' "$vhex" | grep -q "$TARGET_VER_HEX" || log "WARNING: version hex does not contain 0134 pattern"
  local res; res="$(get_resolv)"
  echo "resolv.conf: $res"
  printf '%s' "$res" | grep -q '192.168.1.80' || log "WARNING: resolv.conf is not pinned to $TVIP"

  log "Waiting for mkra / 4K streaming to recover..."
  if wait_mkra 300; then
    log "mkra is up."
  else
    log "WARNING: mkra did not respond within 5 min; check aquos-boot-recovery."
  fi
  sleep 5
  cmd_status

  cat > "$WORK/downgrade-result.json" <<EOF
{
  "completed_at": "$(date -Iseconds)",
  "abs_md5": "$(get_abs_md5 || true)",
  "verinfo_hex": "$(get_verinfo_hex)",
  "resolv_conf": "$(get_resolv | tr '\n' ' ')",
  "pin_service": "$(sudo systemctl is-active $PIN_SERVICE 2>/dev/null || true)"
}
EOF
  log "Done. Result saved to $WORK/downgrade-result.json"
}

case "${1:-downgrade}" in
  downgrade) cmd_downgrade ;;
  rollback)  cmd_rollback ;;
  restore-135) cmd_restore_135 ;;
  status)    cmd_status ;;
  *) echo "Usage: $0 [downgrade|rollback|restore-135|status]"; exit 2 ;;
esac

