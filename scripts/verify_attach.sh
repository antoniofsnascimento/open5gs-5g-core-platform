#!/usr/bin/env bash
# Verification script for 5G Standalone Attach & PDU Session (Phase 3)

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}5G SA Phase 3 - Radio Attachment & PDU Session Verification${NC}"

ALL_TESTS_PASSED=true

# 1. Verify gNodeB N2 Connection to AMF
echo -n "[1/4] Verifying gNodeB N2 (SCTP/NGAP) association with AMF... "
GNB_LOG=$(docker logs ueransim-gnb 2>&1 || true)
if echo "$GNB_LOG" | grep -Fq "NG Setup procedure is successful"; then
    echo -e "${GREEN}PASS${NC} (NGAP Setup Successful)"
else
    echo -e "${RED}FAIL${NC} (gNodeB not associated with AMF)"
    ALL_TESTS_PASSED=false
fi

# 2. Verify UE Registration State (5G-AKA Authentication & Attach)
echo -n "[2/4] Verifying UE 5G-AKA Authentication and 5GMM Registration... "
UE_STATUS=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null || true)
if echo "$UE_STATUS" | grep -q "mm-state: MM-REGISTERED/NORMAL-SERVICE"; then
    echo -e "${GREEN}PASS${NC} (State: MM-REGISTERED/NORMAL-SERVICE)"
else
    echo -e "${RED}FAIL${NC} (UE is not registered)"
    ALL_TESTS_PASSED=false
fi

# 3. Verify PDU Session & TUN Interface
echo -n "[3/4] Verifying PDU Session Establishment & TUN interface... "
PS_STATUS=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)
if echo "$PS_STATUS" | grep -q "state: PS-ACTIVE"; then
    UE_IP=$(echo "$PS_STATUS" | grep "address:" | awk '{print $2}' | paste -sd ',' -)
    echo -e "${GREEN}PASS${NC} (PDU Session Active, IP: ${UE_IP})"
else
    echo -e "${RED}FAIL${NC} (PDU session not active)"
    ALL_TESTS_PASSED=false
fi

# 4. Verify User-Plane End-to-End Data Forwarding (ICMP Ping via uesimtun0)
echo -n "[4/4] Testing User-Plane IP Traffic (ping -I uesimtun0 10.45.0.1)... "
if docker exec ueransim-ue ping -I uesimtun0 -c 3 -W 2 10.45.0.1 &> /dev/null; then
    RTT_AVG=$(docker exec ueransim-ue ping -I uesimtun0 -c 3 -W 2 10.45.0.1 2>/dev/null | tail -1 | awk -F '/' '{print $5}')
    echo -e "${GREEN}PASS${NC} (0% packet loss, avg RTT: ${RTT_AVG} ms)"
else
    echo -e "${RED}FAIL${NC} (ICMP traffic failed to reach UPF)"
    ALL_TESTS_PASSED=false
fi

echo ""
if [ "$ALL_TESTS_PASSED" = true ]; then
    echo -e "${GREEN}All Phase 3 verification criteria passed successfully.${NC}"
    exit 0
else
    echo -e "${RED}One or more Phase 3 verification checks failed.${NC}"
    exit 1
fi
