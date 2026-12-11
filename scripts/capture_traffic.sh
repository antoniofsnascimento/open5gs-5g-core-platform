#!/usr/bin/env bash
# Automated 5G Standalone (SA) Traffic Capture Script (Phase 4)
# Captures control-plane (N1/N2/N4/SBI) and user-plane (N3/ICMP) traffic on 5g_sa_net

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CAPTURES_DIR="${PROJECT_ROOT}/captures"
OUTPUT_FILE="${1:-5g_sa_registration.pcap}"
OUTPUT_PATH="${CAPTURES_DIR}/${OUTPUT_FILE}"
CONTAINER_NAME="5g-traffic-capture"

echo -e "${BLUE}5G SA Phase 4 - Automated Traffic Capture${NC}"
mkdir -p "${CAPTURES_DIR}"

# 1. Identify Docker bridge interface for 5g_sa_net
echo -n "[1/5] Identifying Docker bridge network interface... "
NETWORK_ID=$(docker network inspect 5g_sa_net -f '{{.Id}}' 2>/dev/null || true)
if [ -z "${NETWORK_ID}" ]; then
    echo -e "${RED}FAIL${NC} (Network 5g_sa_net not found. Start Docker stack first.)"
    exit 1
fi

BRIDGE_IF="br-$(echo "${NETWORK_ID}" | cut -c1-12)"
echo -e "${GREEN}OK${NC} (${BRIDGE_IF})"

# 2. Cleanup any preexisting capture container
echo -n "[2/5] Initializing capture session... "
docker rm -f "${CONTAINER_NAME}" &>/dev/null || true
docker run -d \
    --name "${CONTAINER_NAME}" \
    --net=host \
    -v "${CAPTURES_DIR}:/captures" \
    nicolaka/netshoot \
    tcpdump -i "${BRIDGE_IF}" -s 0 -U -w "/captures/${OUTPUT_FILE}" &>/dev/null

sleep 2
if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${GREEN}OK${NC} (Capturing on ${BRIDGE_IF} -> ${OUTPUT_FILE})"
else
    echo -e "${RED}FAIL${NC} (Capture container failed to start)"
    exit 1
fi

# 3. Trigger clean gNodeB NGAP setup and UE 5G-AKA registration
echo -e "[3/5] Triggering full 5G SA signaling sequence..."
echo "  -> Stopping UE and gNodeB 2 (so the UE attaches deterministically to gNodeB 1)..."
GNB2_WAS_RUNNING=false
if docker ps --format '{{.Names}}' | grep -q "^ueransim-gnb2$"; then
    GNB2_WAS_RUNNING=true
fi
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" stop ueransim-ue ueransim-gnb2 &>/dev/null
echo "  -> Restarting gNodeB (initiating NG Setup with AMF)..."
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" restart ueransim-gnb &>/dev/null
sleep 3
echo "  -> Starting UE (initiating 5G-AKA Registration & PDU Session)..."
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" start ueransim-ue &>/dev/null

# 4. Wait for UE registration, PDU session establishment, and generate traffic
echo -n "[4/5] Awaiting UE registration & active PDU session... "
SESSION_ACTIVE=false
for i in {1..25}; do
    PS_STATUS=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)
    if echo "${PS_STATUS}" | grep -qE "state:\s+PS-ACTIVE$" && echo "${PS_STATUS}" | grep -qE "address:\s+[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+"; then
        SESSION_ACTIVE=true
        break
    fi
    sleep 1
done

if [ "${SESSION_ACTIVE}" = true ]; then
    sleep 1
    PS_STATUS=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)
    UE_IP=$(echo "${PS_STATUS}" | grep "address:" | awk '{print $2}' | paste -sd ',' -)
    echo -e "${GREEN}ACTIVE${NC} (UE IP: ${UE_IP})"
    echo "  -> Generating N3 GTP-U user-plane ICMP traffic on uesimtun0 (5QI 9)..."
    docker exec ueransim-ue ping -I uesimtun0 -c 3 -W 2 10.45.0.1 || true
    if docker exec ueransim-ue ip link show uesimtun1 &>/dev/null; then
        echo "  -> Generating N3 GTP-U user-plane ICMP traffic on uesimtun1 (5QI 7)..."
        docker exec ueransim-ue ping -I uesimtun1 -c 3 -W 2 10.45.0.1 || true
    fi
else
    echo -e "${YELLOW}WARNING${NC} (PDU session did not become active in time; stopping capture)"
fi

sleep 2

if [ "${GNB2_WAS_RUNNING}" = true ]; then
    docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" --profile ueransim start ueransim-gnb2 &>/dev/null
fi

# 5. Stop capture and verify output
echo -n "[5/5] Finalizing packet capture... "
docker stop "${CONTAINER_NAME}" &>/dev/null || true
docker rm "${CONTAINER_NAME}" &>/dev/null || true

if [ -f "${OUTPUT_PATH}" ]; then
    SIZE=$(ls -lh "${OUTPUT_PATH}" | awk '{print $5}')
    echo -e "${GREEN}DONE${NC}"
    echo -e "Saved: ${BLUE}${OUTPUT_PATH}${NC} (${SIZE})"
else
    echo -e "${RED}FAIL${NC} (Capture file was not created)"
    exit 1
fi
