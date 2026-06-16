#!/bin/bash
# ==============================================================
#  Proxmox VE – Switch to No-Subscription Repository
#  then run apt update & full-upgrade
# ==============================================================
set -euo pipefail

# ── Colour helpers ────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Root check ────────────────────────────────────────────────
[[ $EUID -ne 0 ]] && error "Run this script as root (sudo or su -)."

# ── Detect PVE version ────────────────────────────────────────
if ! command -v pveversion &>/dev/null; then
    error "pveversion not found. Is this a Proxmox VE host?"
fi

PVE_MAJOR=$(pveversion | grep -oP 'pve-manager/\K[0-9]+')
info "Detected Proxmox VE major version: ${PVE_MAJOR}"

CODENAME=$(grep VERSION_CODENAME /etc/os-release | cut -d= -f2)
info "Debian codename: ${CODENAME}"

# ── File paths ────────────────────────────────────────────────
ENT_LIST="/etc/apt/sources.list.d/pve-enterprise.list"
CEPH_LIST="/etc/apt/sources.list.d/ceph.list"
NOSUB_LIST="/etc/apt/sources.list.d/pve-no-subscription.list"

# ── 1. Disable Enterprise repository ─────────────────────────
info "Disabling Enterprise repository …"
if [[ -f "$ENT_LIST" ]]; then
    cp -n "${ENT_LIST}" "${ENT_LIST}.bak" && info "Backup → ${ENT_LIST}.bak"
    # Comment out every non-empty, non-comment line
    sed -i 's|^deb |#deb |g' "$ENT_LIST"
    success "Enterprise repo disabled."
else
    warn "${ENT_LIST} not found – skipping."
fi

# ── 2. Disable Enterprise Ceph repository (if present) ───────
if [[ -f "$CEPH_LIST" ]]; then
    info "Disabling Enterprise Ceph repository …"
    cp -n "${CEPH_LIST}" "${CEPH_LIST}.bak" && info "Backup → ${CEPH_LIST}.bak"
    sed -i 's|^deb |#deb |g' "$CEPH_LIST"
    success "Enterprise Ceph repo disabled."
fi

# ── 3. Add / refresh No-Subscription repository ───────────────
NOSUB_LINE="deb http://download.proxmox.com/debian/pve ${CODENAME} pve-no-subscription"

info "Configuring No-Subscription repository …"
if [[ -f "$NOSUB_LIST" ]]; then
    cp -n "${NOSUB_LIST}" "${NOSUB_LIST}.bak"
    warn "${NOSUB_LIST} already exists – overwriting."
fi

echo "$NOSUB_LINE" > "$NOSUB_LIST"
success "No-Subscription repo written to ${NOSUB_LIST}"

# ── 4. Add No-Subscription Ceph repo for PVE 8+ ──────────────
if [[ "$PVE_MAJOR" -ge 8 ]]; then
    CEPH_NOSUB_LIST="/etc/apt/sources.list.d/ceph-no-subscription.list"
    CEPH_NOSUB_LINE="deb http://download.proxmox.com/debian/ceph-reef ${CODENAME} no-subscription"
    if [[ ! -f "$CEPH_NOSUB_LIST" ]]; then
        echo "$CEPH_NOSUB_LINE" > "$CEPH_NOSUB_LIST"
        success "Ceph No-Subscription repo written to ${CEPH_NOSUB_LIST}"
    else
        info "Ceph No-Subscription repo already present – skipping."
    fi
fi

# ── 5. Remove the nag subscription notice (optional) ─────────
JS_FILE="/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"
if [[ -f "$JS_FILE" ]]; then
    if grep -q "No valid subscription" "$JS_FILE"; then
        info "Patching subscription nag in proxmoxlib.js …"
        cp -n "${JS_FILE}" "${JS_FILE}.bak"
        sed -Ezi 's/(Ext\.Msg\.show\(\{[^}]*title: gettext\(.No valid subscription)/void(\1/g' "$JS_FILE" \
            && success "Subscription nag patched." \
            || warn "Nag patch failed – continuing anyway."
    else
        info "Subscription nag already patched or not found."
    fi
else
    warn "${JS_FILE} not found – nag removal skipped."
fi

# ── 6. apt update ─────────────────────────────────────────────
info "Running apt-get update …"
apt-get update 2>&1 | grep -v "^Hit\|^Get\|^Ign\|^Reading\|^$" || true
success "Package lists updated."

# ── 7. apt full-upgrade ───────────────────────────────────────
info "Running apt-get full-upgrade (non-interactive) …"
DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold"
success "System fully upgraded."

# ── 8. Clean up ───────────────────────────────────────────────
info "Cleaning up …"
apt-get autoremove -y &>/dev/null
apt-get autoclean  -y &>/dev/null
success "Cleanup done."

# ── Done ──────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}══════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  All done! Proxmox is on the No-Sub repo and    ${NC}"
echo -e "${GREEN}  fully up-to-date.                               ${NC}"
echo -e "${GREEN}  Reboot recommended if the kernel was updated.   ${NC}"
echo -e "${GREEN}══════════════════════════════════════════════════${NC}"
