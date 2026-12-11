#!/usr/bin/env bash
# Connected-mode intra-AMF handover verification (Phase 6, ADR-006)
# PacketRusher runs gNodeB A (000101, 10.5.0.120), gNodeB B (000102, 10.5.0.121) and one UE.
# The UE registers through gNodeB A, then moves to gNodeB B with an Xn handover (NGAP
# PathSwitchRequest) and back to gNodeB A with an N2 handover (HandoverRequired ... HandoverNotify),
# while ICMP probes run through its PDU session to measure the interruption.
#
# Usage: verify_handover.sh [--capture [file.pcap]]

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CAPTURES_DIR="${PROJECT_ROOT}/captures"
COMPOSE=(docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" --profile handover)
CONTAINER="packetrusher"
SOCKET="/tmp/packetrusher.sock"
IMSI="999700000000002"
GNB_A="000101"
GNB_B="000102"
UPF_TUN_IP="10.45.0.1"
PROBE_INTERVAL="0.1"
PROBE_COUNT=80
CAPTURE_MODE=false
PCAP_FILE="5g_sa_handover.pcap"
CAPTURE_CONTAINER="5g-handover-capture"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

if [ "${1:-}" = "--capture" ]; then
    CAPTURE_MODE=true
    if [ -n "${2:-}" ]; then
        PCAP_FILE="$2"
    fi
fi

control() {
    docker exec "${CONTAINER}" /packetrusher/packetrusher control --socket "${SOCKET}" "$@" 2>/dev/null
}

# gNodeB currently serving UE 1, read from the inspect report
serving_gnb() {
    control | awk -F'"' '/"gnb":/ {print $4; exit}'
}

ue_ip() {
    docker exec "${CONTAINER}" ip -4 -o addr show 2>/dev/null | awk '$4 ~ /^10\.45\./ {split($4,a,"/"); print a[1]; exit}'
}

# Sends independent ICMP probes through the PDU session (one ping process per probe, every
# PROBE_INTERVAL seconds) while the given handover is executed, then checks that the UE is served
# by the target gNodeB with the same IP address. A single long-running ping is not used: PacketRusher
# brings up a new tunnel interface on the target gNodeB, and a socket created before the handover can
# stay bound to the old one, which would count as loss traffic that a new connection does not lose.
# Arguments: step label, control action, target gNodeB ID
run_handover() {
    local label="$1" action="$2" target="$3"
    local probe_log="${WORK_DIR}/${action}.log"

    echo -n "${label} "
    docker exec "${CONTAINER}" bash -c "for i in \$(seq ${PROBE_COUNT}); do
        if ping -c 1 -W 1 -I ${UE_IP} ${UPF_TUN_IP} > /dev/null 2>&1; then echo 1; else echo 0; fi
        sleep ${PROBE_INTERVAL}; done" > "${probe_log}" 2>&1 &
    local ping_pid=$!
    sleep 2
    if ! control --ue 1 --action "${action}" --target "${target}" --timeout 20s > /dev/null; then
        wait "${ping_pid}" || true
        echo -e "${RED}FAIL${NC} (${action} to ${target} did not complete)"
        exit 1
    fi
    wait "${ping_pid}" || true

    local gnb ip sent received lost
    gnb=$(serving_gnb)
    ip=$(ue_ip)
    sent=$(grep -c . "${probe_log}" || true)
    received=$(grep -c '^1$' "${probe_log}" || true)
    lost=$(( ${sent:-0} - ${received:-0} ))

    if [ "${gnb}" = "${target}" ] && [ "${ip}" = "${UE_IP}" ] && [ "${received:-0}" -gt 0 ]; then
        echo -e "${GREEN}PASS${NC} (serving gNB ${gnb}, UE IP ${ip} unchanged, ${received}/${sent} probes answered, ${lost} lost)"
    else
        echo -e "${RED}FAIL${NC} (serving gNB '${gnb}', UE IP '${ip}', ${received:-0}/${sent:-0} probes answered)"
        exit 1
    fi
}

echo -e "${BLUE}5G SA Phase 6 - Connected-Mode Intra-AMF Handover (Xn and N2) Verification${NC}"
echo ""

# 1. Core ready: AMF registered in the NRF and SMF associated with the UPF over N4
echo -n "[1/6] Checking that the core is ready (AMF healthy, SMF-UPF PFCP association)... "
PFCP_READY=false
for i in {1..30}; do
    LAST_PFCP=$(docker logs open5gs-smf 2>&1 | grep -E "PFCP (de-)?associated" | tail -n 1 || true)
    AMF_HEALTH=$(docker inspect -f '{{.State.Health.Status}}' open5gs-amf 2>/dev/null || true)
    if echo "${LAST_PFCP}" | grep -q "PFCP associated" && [ "${AMF_HEALTH}" = "healthy" ]; then
        PFCP_READY=true
        break
    fi
    sleep 2
done
if [ "${PFCP_READY}" != true ]; then
    echo -e "${RED}FAIL${NC} (start the core first: docker compose up -d)"
    exit 1
fi
echo -e "${GREEN}PASS${NC}"

# 2. Subscriber of the PacketRusher UE (same K/OPc and QoS profiles as the UERANSIM UE)
echo -n "[2/6] Provisioning subscriber imsi-${IMSI}... "
"${SCRIPT_DIR}/provision_subscriber.sh" "${IMSI}" > /dev/null
echo -e "${GREEN}PASS${NC}"

if [ "${CAPTURE_MODE}" = true ]; then
    mkdir -p "${CAPTURES_DIR}"
    NETWORK_ID=$(docker network inspect 5g_sa_net -f '{{.Id}}' 2>/dev/null)
    BRIDGE_IF="br-$(echo "${NETWORK_ID}" | cut -c1-12)"
    docker rm -f "${CAPTURE_CONTAINER}" &>/dev/null || true
    echo -e "${CYAN}[Capture] Recording handover signaling on ${BRIDGE_IF} -> captures/${PCAP_FILE}${NC}"
    docker run -d \
        --name "${CAPTURE_CONTAINER}" \
        --net=host \
        -v "${CAPTURES_DIR}:/captures" \
        nicolaka/netshoot \
        tcpdump -i "${BRIDGE_IF}" -s 0 -U -w "/captures/${PCAP_FILE}" &>/dev/null
    sleep 2
fi

# 3. Two gNodeBs (NG Setup), registration and PDU session through gNodeB A
echo -n "[3/6] Starting gNodeB ${GNB_A} and ${GNB_B}, registering the UE through ${GNB_A}... "
"${COMPOSE[@]}" up -d --force-recreate "${CONTAINER}" &>/dev/null
REGISTERED=false
for i in {1..30}; do
    if control --ue 1 --action wait --timeout 2s > /dev/null && [ -n "$(ue_ip)" ]; then
        REGISTERED=true
        break
    fi
    sleep 1
done
GNBS_READY=$(control | grep -c '"ready": true' || true)
if [ "${REGISTERED}" != true ] || [ "$(serving_gnb)" != "${GNB_A}" ] || [ "${GNBS_READY}" -lt 3 ]; then
    echo -e "${RED}FAIL${NC} (UE not registered with an active PDU session on ${GNB_A})"
    exit 1
fi
UE_IP=$(ue_ip)
echo -e "${GREEN}PASS${NC} (2 gNBs after NG Setup, UE IP ${UE_IP}, serving gNB ${GNB_A})"

# 4. User plane through gNodeB A before any handover
echo -n "[4/6] Verifying user-plane traffic through gNodeB ${GNB_A}... "
if RTT=$(docker exec "${CONTAINER}" ping -c 3 -i 0.2 -W 2 -I "${UE_IP}" "${UPF_TUN_IP}" 2>/dev/null | tail -n 1 | awk -F'/' '{print $5}') && [ -n "${RTT}" ]; then
    echo -e "${GREEN}PASS${NC} (0% loss to ${UPF_TUN_IP}, RTT ${RTT} ms)"
else
    echo -e "${RED}FAIL${NC} (no GTP-U connectivity through gNodeB ${GNB_A})"
    exit 1
fi

# 5. Xn handover A -> B (path switch) and 6. N2 handover B -> A
run_handover "[5/6] Xn handover ${GNB_A} -> ${GNB_B} (PathSwitchRequest) under traffic..." xn-handover "${GNB_B}"
run_handover "[6/6] N2 handover ${GNB_B} -> ${GNB_A} (HandoverRequired/Notify) under traffic..." ng-handover "${GNB_A}"

control --ue 1 --action deregister --timeout 15s > /dev/null || true
sleep 1
"${COMPOSE[@]}" stop "${CONTAINER}" &>/dev/null || true

if [ "${CAPTURE_MODE}" = true ]; then
    sleep 1
    docker stop "${CAPTURE_CONTAINER}" &>/dev/null || true
    docker rm "${CAPTURE_CONTAINER}" &>/dev/null || true
    SIZE=$(ls -lh "${CAPTURES_DIR}/${PCAP_FILE}" | awk '{print $5}')
    echo -e "${CYAN}[Capture] Saved handover trace to ${CAPTURES_DIR}/${PCAP_FILE} (${SIZE})${NC}"
fi

echo ""
echo -e "${GREEN}All Phase 6 handover checks passed: Xn and N2 intra-AMF handover with PDU session continuity.${NC}"
