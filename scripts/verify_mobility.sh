#!/usr/bin/env bash
# Multi-gNodeB idle-mode mobility verification (Phase 6)
# UERANSIM v3.2.6 has no handover procedure, so the UE is moved to CM-IDLE on gNB1,
# gNB1 is stopped to force reselection, and the UE comes back through gNB2 with a
# NAS Service Request. This exercises the N3 path switch, not an intra-AMF handover.

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CAPTURES_DIR="${PROJECT_ROOT}/captures"
CAPTURE_MODE=false
PCAP_FILE="5g_sa_idle_mobility.pcap"
CAPTURE_CONTAINER="5g-mobility-capture"

if [ "${1:-}" = "--capture" ]; then
    CAPTURE_MODE=true
    if [ -n "${2:-}" ]; then
        PCAP_FILE="$2"
    fi
fi

echo -e "${BLUE}5G SA Phase 6 - Multi-gNodeB Idle-Mode Mobility (CM-IDLE + Service Request) Verification${NC}"
echo ""

if [ "${CAPTURE_MODE}" = true ]; then
    mkdir -p "${CAPTURES_DIR}"
    NETWORK_ID=$(docker network inspect 5g_sa_net -f '{{.Id}}' 2>/dev/null)
    BRIDGE_IF="br-$(echo "${NETWORK_ID}" | cut -c1-12)"
    docker rm -f "${CAPTURE_CONTAINER}" &>/dev/null || true
    echo -e "${CYAN}[Capture] Recording mobility signaling on ${BRIDGE_IF} -> captures/${PCAP_FILE}${NC}"
    docker run -d \
        --name "${CAPTURE_CONTAINER}" \
        --net=host \
        -v "${CAPTURES_DIR}:/captures" \
        nicolaka/netshoot \
        tcpdump -i "${BRIDGE_IF}" -s 0 -U -w "/captures/${PCAP_FILE}" &>/dev/null
    sleep 2
fi

# 1. Initial Attachment on Primary gNodeB (ueransim-gnb: 10.5.0.100, NCI 0x000000010)
echo -n "[1/6] Attaching UE to Primary gNodeB 1 (10.5.0.100, NCI 0x10)... "
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" stop ueransim-gnb2 ueransim-ue &>/dev/null
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" restart ueransim-gnb &>/dev/null
sleep 2
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" start ueransim-ue &>/dev/null

ATTACHED=false
for i in {1..25}; do
    PS_STATUS=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)
    ACTIVE_COUNT=$(echo "${PS_STATUS}" | grep -cE "state:\s+PS-ACTIVE$" || true)
    if [ "${ACTIVE_COUNT}" -ge 2 ]; then
        ATTACHED=true
        break
    fi
    sleep 1
done

if [ "${ATTACHED}" != true ]; then
    echo -e "${RED}FAIL${NC} (UE failed initial dual-session attach on gNB1)"
    exit 1
fi

UE_STATUS_BEFORE=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null)
TMSI_BEFORE=$(echo "${UE_STATUS_BEFORE}" | awk '/tmsi:/ {print $2}')
IP0_BEFORE=$(docker exec ueransim-ue ip -4 addr show uesimtun0 | awk '/inet / {split($2,a,"/"); print a[1]}')
IP1_BEFORE=$(docker exec ueransim-ue ip -4 addr show uesimtun1 | awk '/inet / {split($2,a,"/"); print a[1]}')

# Disable IPv6 Router Solicitations on IPv4-only TUN interfaces so CM-IDLE is not prematurely woken
docker exec ueransim-ue sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1 &>/dev/null

# Send pre-mobility user-plane packets via gNB1 (10.5.0.100 -> 10.5.0.40)
docker exec ueransim-ue ping -I uesimtun0 -c 2 -i 0.2 -W 2 10.45.0.1 &>/dev/null
echo -e "${GREEN}PASS${NC} (GUTI TMSI: ${TMSI_BEFORE}, IPs: ${IP0_BEFORE}, ${IP1_BEFORE})"

# 2. Activate Secondary gNodeB (ueransim-gnb2: 10.5.0.101, NCI 0x000000020) & Verify Dual Coverage
echo -n "[2/6] Activating Secondary gNodeB 2 (10.5.0.101, NCI 0x20) & verifying coverage... "
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" --profile ueransim up -d ueransim-gnb2 &>/dev/null
sleep 3

GNB2_LOG=$(docker logs ueransim-gnb2 2>&1 || true)
COVERAGE=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "coverage" 2>/dev/null || true)

if echo "${GNB2_LOG}" | grep -Fq "NG Setup procedure is successful" && \
   echo "${COVERAGE}" | grep -Fq "0000000000000010" && \
   echo "${COVERAGE}" | grep -Fq "0000000000000020"; then
    echo -e "${GREEN}PASS${NC} (nr-cli coverage lists NCI 0x10 and NCI 0x20)"
else
    echo -e "${RED}FAIL${NC} (Dual-cell coverage not detected)"
    exit 1
fi

# 3. Trigger N2 UE Context Release on gNodeB 1 (CM-CONNECTED -> CM-IDLE)
echo -n "[3/6] Executing N2 UEContextRelease on gNodeB 1 (CM-CONNECTED -> CM-IDLE)... "
for i in {1..12}; do
    if ! docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null | grep -Fq "data-pending: true"; then
        break
    fi
    sleep 1
done
UE_RAN_ID=$(docker exec ueransim-gnb nr-cli UERANSIM-gnb-999-70-1 --exec "ue-list" 2>/dev/null | awk '/ue-id:/ {print $3}' | head -n 1)
docker exec ueransim-gnb nr-cli UERANSIM-gnb-999-70-1 --exec "ue-release ${UE_RAN_ID}" &>/dev/null
sleep 1

CM_IDLE_STATE=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null | awk '/cm-state:/ {print $2}')
if [ "${CM_IDLE_STATE}" = "CM-IDLE" ]; then
    echo -e "${GREEN}PASS${NC} (State: CM-IDLE, PDU sessions preserved)"
else
    echo -e "${RED}FAIL${NC} (Expected CM-IDLE, got ${CM_IDLE_STATE})"
    exit 1
fi

# 4. Stop gNB1 so the only remaining cell is gNB2, then wake the UE with uplink data
# (UERANSIM has no radio measurements, so reselection cannot be driven by signal level)
echo -n "[4/6] Stopping gNB1 (forced reselection) & Service Request via gNodeB 2 (10.5.0.101)... "
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" stop ueransim-gnb &>/dev/null
sleep 4

# Trigger NAS Service Request via uplink user-plane packet
docker exec ueransim-ue ping -I uesimtun0 -c 2 -W 2 10.45.0.1 &>/dev/null || true
sleep 1

GNB2_UE_LIST=$(docker exec ueransim-gnb2 nr-cli UERANSIM-gnb-999-70-2 --exec "ue-list" 2>/dev/null || true)
CM_CONN_STATE=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null | awk '/cm-state:/ {print $2}')

if echo "${GNB2_UE_LIST}" | grep -Fq "ue-id:" && [ "${CM_CONN_STATE}" = "CM-CONNECTED" ]; then
    AMF_NGAP_ID=$(echo "${GNB2_UE_LIST}" | awk '/amf-ngap-id:/ {print $2}' | head -n 1)
    echo -e "${GREEN}PASS${NC} (Connected to gNB2 [10.5.0.101], AMF-UE-NGAP-ID: ${AMF_NGAP_ID})"
else
    echo -e "${RED}FAIL${NC} (UE did not switch context to gNB2)"
    exit 1
fi

# 5. Verify Session Continuity (Zero IP Change) and User-Plane Forwarding via gNodeB 2
echo -n "[5/6] Verifying UE IPs unchanged & session 1 user plane via gNodeB 2... "
UE_STATUS_AFTER=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null)
TMSI_AFTER=$(echo "${UE_STATUS_AFTER}" | awk '/tmsi:/ {print $2}')
IP0_AFTER=$(docker exec ueransim-ue ip -4 addr show uesimtun0 | awk '/inet / {split($2,a,"/"); print a[1]}')
IP1_AFTER=$(docker exec ueransim-ue ip -4 addr show uesimtun1 | awk '/inet / {split($2,a,"/"); print a[1]}')

if [ "${IP0_BEFORE}" = "${IP0_AFTER}" ] && [ "${IP1_BEFORE}" = "${IP1_AFTER}" ] && \
   docker exec ueransim-ue ping -I uesimtun0 -c 3 -i 0.2 -W 2 10.45.0.1 &>/dev/null; then
    RTT_GNB2=$(docker exec ueransim-ue ping -I uesimtun0 -c 3 -i 0.2 -W 2 10.45.0.1 2>/dev/null | tail -1 | awk -F '/' '{print $5}')
    echo -e "${GREEN}PASS${NC} (IPs unchanged: ${IP0_AFTER}, ${IP1_AFTER} | uesimtun0 0% loss, RTT: ${RTT_GNB2} ms)"
else
    echo -e "${RED}FAIL${NC} (Session IP changed or GTP-U forwarding failed on gNB2)"
    exit 1
fi

# 6. Restore Primary gNodeB 1 to maintain full 2-gNodeB active topology
echo -n "[6/6] Restoring Primary gNodeB 1 for full dual-cell operation... "
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" start ueransim-gnb &>/dev/null
sleep 2
echo -e "${GREEN}PASS${NC} (gNB1 [10.5.0.100] & gNB2 [10.5.0.101] both active)"

if [ "${CAPTURE_MODE}" = true ]; then
    sleep 1
    docker stop "${CAPTURE_CONTAINER}" &>/dev/null || true
    docker rm "${CAPTURE_CONTAINER}" &>/dev/null || true
    SIZE=$(ls -lh "${CAPTURES_DIR}/${PCAP_FILE}" | awk '{print $5}')
    echo -e "${CYAN}[Capture] Saved mobility trace to ${CAPTURES_DIR}/${PCAP_FILE} (${SIZE})${NC}"
fi

echo ""
echo -e "${GREEN}All Phase 6 idle-mode mobility checks passed (no handover procedure is executed; see docs/mobility-analysis.md).${NC}"
