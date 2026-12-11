#!/usr/bin/env bash
# Automated 5G Standalone (SA) Signaling Analysis and Protocol Dissection (Phase 4)
# Leverages containerized Wireshark/tshark to dissect control and user-plane flows

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CAPTURES_DIR="${PROJECT_ROOT}/captures"
PCAP_FILE="${1:-${CAPTURES_DIR}/5g_sa_registration.pcap}"

if [ ! -f "${PCAP_FILE}" ]; then
    echo -e "${RED}Error: Packet capture file not found at ${PCAP_FILE}${NC}"
    echo "Run ./scripts/capture_traffic.sh first to generate the capture."
    exit 1
fi

PCAP_DIR="$(cd "$(dirname "${PCAP_FILE}")" && pwd)"
PCAP_NAME="$(basename "${PCAP_FILE}")"

echo -e "${BLUE}5G Standalone (SA) Protocol & Signaling Flow Analysis (Phase 4)${NC}"
echo -e "Analyzed Capture: ${CYAN}${PCAP_FILE}${NC} ($(ls -lh "${PCAP_FILE}" | awk '{print $5}'))"
echo ""

# The AMF negotiates 5G-EA0, so NAS after the Security Mode Command is plain text
# behind a "ciphered" security header; null_decipher lets tshark decode it.
run_tshark() {
    docker run --rm \
        -v "${PCAP_DIR}:/captures:ro" \
        nicolaka/netshoot \
        tshark -o nas-5gs.null_decipher:TRUE -r "/captures/${PCAP_NAME}" "$@"
}

# 1. Protocol Hierarchy
echo -e "${CYAN}[1/5] Protocol Hierarchy Distribution${NC}"
run_tshark -q -z io,phs
echo ""

# 2. N2 / NGAP & N1 / NAS-5GS Signaling Sequence
echo -e "${CYAN}[2/5] N2 (NGAP / SCTP) & N1 (NAS-5GS) Control-Plane Sequence${NC}"
printf "%-7s %-15s %-15s %s\n" "FRAME" "SOURCE" "DESTINATION" "3GPP MESSAGE / PROCEDURE"
printf "%-7s %-15s %-15s %s\n" "------" "---------------" "---------------" "----------------------------------------"
run_tshark -Y "ngap" -T fields \
    -e frame.number \
    -e ip.src \
    -e ip.dst \
    -e _ws.col.Info | while IFS=$'\t' read -r frame src dst info; do
    printf "%-7s %-15s %-15s %s\n" "${frame}" "${src}" "${dst}" "${info}"
done
echo ""

# 3. N4 / PFCP Session Management Signaling
echo -e "${CYAN}[3/5] N4 (PFCP / UDP) Session Control Procedures (SMF <-> UPF)${NC}"
printf "%-7s %-15s %-15s %-10s %s\n" "FRAME" "SOURCE" "DESTINATION" "MSG TYPE" "PFCP PROCEDURE"
printf "%-7s %-15s %-15s %-10s %s\n" "------" "---------------" "---------------" "----------" "----------------------------------------"
run_tshark -Y "pfcp" -T fields \
    -e frame.number \
    -e ip.src \
    -e ip.dst \
    -e pfcp.msg_type \
    -e _ws.col.Info | while IFS=$'\t' read -r frame src dst msgtype info; do
    printf "%-7s %-15s %-15s %-10s %s\n" "${frame}" "${src}" "${dst}" "${msgtype}" "${info}"
done
echo ""

# 4. N3 / GTP-U User-Plane Encapsulation
echo -e "${CYAN}[4/5] N3 (GTP-U / UDP) User-Plane Forwarding (gNodeB <-> UPF)${NC}"
printf "%-7s %-25s %-25s %-12s %s\n" "FRAME" "GTP-U SRC -> DST" "INNER IP FLOW" "TEID" "PAYLOAD SUMMARY"
printf "%-7s %-25s %-25s %-12s %s\n" "------" "-------------------------" "-------------------------" "------------" "--------------------------------"
run_tshark -Y "gtp" -T fields \
    -e frame.number \
    -e ip.src \
    -e ip.dst \
    -e gtp.teid \
    -e _ws.col.Info | while IFS=$'\t' read -r frame src dst teid info; do
    SRC_OUTER=$(echo "${src}" | cut -d',' -f1)
    SRC_INNER=$(echo "${src}" | cut -d',' -f2)
    DST_OUTER=$(echo "${dst}" | cut -d',' -f1)
    DST_INNER=$(echo "${dst}" | cut -d',' -f2)
    printf "%-7s %-25s %-25s %-12s %s\n" "${frame}" "${SRC_OUTER} -> ${DST_OUTER}" "${SRC_INNER} -> ${DST_INNER}" "${teid}" "${info}"
done
echo ""

# 5. Verification Checklist
echo -e "${CYAN}[5/5] 3GPP Signaling & Data Plane Conformance Checklist${NC}"
MISSING_COUNT=0
check_presence() {
    local label="$1"
    local filter="$2"
    echo -n "  - ${label}... "
    local frames
    frames=$(run_tshark -Y "${filter}" -T fields -e frame.number 2>/dev/null | paste -sd ',' - || true)
    if [ -n "${frames}" ]; then
        local frame_count
        frame_count=$(echo "${frames}" | tr ',' '\n' | wc -l | tr -d ' ')
        if [ "${frame_count}" -gt 8 ]; then
            frames="$(echo "${frames}" | cut -d',' -f1-8),... (${frame_count} frames)"
        fi
        echo -e "${GREEN}FOUND${NC} (frames ${frames})"
    else
        echo -e "${RED}MISSING${NC}"
        MISSING_COUNT=$((MISSING_COUNT + 1))
    fi
}

check_presence "N2 NGAP: NG Setup (Request/Response)" "ngap.procedureCode == 21"
check_presence "N2 NGAP: Initial UE Message (Registration Request)" "ngap.procedureCode == 15"
check_presence "N1 NAS: 5G-AKA Authentication Request / Response" "nas_5gs.mm.message_type == 0x56 || nas_5gs.mm.message_type == 0x57"
check_presence "N1 NAS: Security Mode Command" "nas_5gs.mm.message_type == 0x5d"
check_presence "N2 NGAP: Initial Context Setup (KgNB)" "ngap.procedureCode == 14"
check_presence "N1 NAS: Registration Accept" "nas_5gs.mm.message_type == 0x42"
check_presence "N1 NAS: PDU Session Establishment Request" "nas_5gs.sm.message_type == 0xc1"
check_presence "N1 NAS: PDU Session Establishment Accept" "nas_5gs.sm.message_type == 0xc2"
check_presence "N2 NGAP: PDU Session Resource Setup" "ngap.procedureCode == 29"
check_presence "N4 PFCP: Session Establishment (SMF <-> UPF)" "pfcp.msg_type == 50 || pfcp.msg_type == 51"
check_presence "N4 PFCP: Session Modification (gNodeB F-TEID binding)" "pfcp.msg_type == 52 || pfcp.msg_type == 53"
check_presence "N3 GTP-U: Encapsulated User-Plane Traffic (ICMP)" "gtp && icmp"
check_presence "SBI HTTP/2: Core Microservice Transactions" "http2"

echo ""
if [ "${MISSING_COUNT}" -eq 0 ]; then
    echo -e "${GREEN}All 13 procedures were found in the capture.${NC}"
else
    echo -e "${RED}${MISSING_COUNT} procedure(s) missing from the capture.${NC}"
    exit 1
fi
