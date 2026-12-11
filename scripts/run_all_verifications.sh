#!/usr/bin/env bash
# Master End-to-End Verification & Evaluation Orchestrator for 5G Standalone Platform (Phase 8)
# Sequentially executes all 8 architectural, signaling, QoS, mobility, handover and cryptographic test suites

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
START_TS=$(date +%s)
TOTAL_STAGES=8

echo -e "${BLUE}5G Standalone (SA) Platform - Master End-to-End Evaluation Suite (Phase 8)${NC}"
echo ""

STAGE_RESULTS=()

run_stage() {
    local stage_num="$1"
    local stage_title="$2"
    shift 2
    echo -e "${CYAN}>>> [Stage ${stage_num}/${TOTAL_STAGES}] ${stage_title}${NC}"
    if "$@"; then
        STAGE_RESULTS+=("Stage ${stage_num}: ${stage_title}|PASS")
        echo -e "${GREEN}<<< [Stage ${stage_num}/${TOTAL_STAGES}] PASSED${NC}"
    else
        STAGE_RESULTS+=("Stage ${stage_num}: ${stage_title}|FAIL")
        echo -e "${RED}<<< [Stage ${stage_num}/${TOTAL_STAGES}] FAILED${NC}"
        exit 1
    fi
    echo ""
}

check_core_and_provision() {
    local running_count
    running_count=$(docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" --profile ueransim ps --status running -q | wc -l | tr -d ' ')
    echo "Active 5G SA Containers: ${running_count}/14"
    if [ "${running_count}" -lt 13 ]; then
        echo "Starting 5G SA stack..."
        docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" --profile ueransim up -d
        sleep 5
    fi
    "${SCRIPT_DIR}/provision_subscriber.sh"
}

run_stage 1 "Environment & Container Engine Validation (Phase 1)" \
    "${SCRIPT_DIR}/validate_environment.sh"

run_stage 2 "5G Core Deployment & Dual-5QI Subscriber Provisioning (Phase 2)" \
    check_core_and_provision

run_stage 3 "Multi-gNodeB Mobility & N2/N3 Tunnel Switchover (Phase 6)" \
    "${SCRIPT_DIR}/verify_mobility.sh"

run_stage 4 "Radio Attachment & User-Plane Connectivity Verification (Phase 3)" \
    "${SCRIPT_DIR}/verify_attach.sh"

run_stage 5 "3GPP Control & User-Plane Protocol Dissection (Phase 4)" \
    "${SCRIPT_DIR}/analyze_signaling.sh" "${PROJECT_ROOT}/captures/5g_sa_registration.pcap"

# Ensure both PDU sessions have active user-plane tunnels before running dual-session iperf3 benchmark
docker compose -f "${PROJECT_ROOT}/docker-compose.yaml" restart ueransim-ue &>/dev/null
for i in {1..20}; do
    PS_OUT=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)
    if [ "$(echo "${PS_OUT}" | grep -cE "state:\s+PS-ACTIVE$" || true)" -ge 2 ]; then
        break
    fi
    sleep 1
done

run_stage 6 "QoS & 5QI Traffic Differentiation Benchmark (Phase 5)" \
    "${SCRIPT_DIR}/benchmark_qos.sh"

run_stage 7 "5G-AKA Cryptographic Hierarchy & NAS Security Audit (Phase 7)" \
    "${SCRIPT_DIR}/audit_security.sh" "${PROJECT_ROOT}/captures/5g_sa_registration.pcap"

run_stage 8 "Connected-Mode Xn & N2 Intra-AMF Handover (Phase 6)" \
    "${SCRIPT_DIR}/verify_handover.sh"

END_TS=$(date +%s)
ELAPSED=$((END_TS - START_TS))

echo -e "${BLUE}Consolidated 5G Standalone Platform Evaluation Scorecard${NC}"
printf "%-68s %-10s\n" "EVALUATION STAGE" "STATUS"
printf "%-68s %-10s\n" "--------------------------------------------------------------------" "--------"
for entry in "${STAGE_RESULTS[@]}"; do
    title="${entry%%|*}"
    status="${entry##*|}"
    printf "%-68s ${GREEN}%-10s${NC}\n" "${title}" "${status}"
done
echo ""
echo -e "${GREEN}All ${TOTAL_STAGES}/${TOTAL_STAGES} end-to-end 5G Standalone verification stages passed in ${ELAPSED}s.${NC}"
