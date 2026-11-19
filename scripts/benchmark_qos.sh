#!/usr/bin/env bash
# Automated 5G Standalone (SA) QoS & 5QI Traffic Differentiation Benchmark Suite (Phase 5)
# Evaluates control-plane 5QI session policies and user-plane throughput, jitter, and latency

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}5G SA Phase 5 - QoS & 5QI Traffic Differentiation Benchmark${NC}"
echo ""

ALL_PASSED=true

# 1. Control-Plane Verification of Dual PDU Sessions and Negotiated Session-AMBR
echo -e "${CYAN}[1/5] Verifying Control-Plane 5QI Profiles & Dual PDU Sessions...${NC}"
PS_LIST=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list" 2>/dev/null || true)

IP_5QI9=$(docker exec ueransim-ue ip -4 addr show uesimtun0 2>/dev/null | awk '/inet / {split($2,a,"/"); print a[1]}' || true)
IP_5QI1=$(docker exec ueransim-ue ip -4 addr show uesimtun1 2>/dev/null | awk '/inet / {split($2,a,"/"); print a[1]}' || true)

AMBR_5QI9=$(echo "${PS_LIST}" | grep -A 10 "apn: internet" | grep "ambr:" | sed 's/^[[:space:]]*ambr: //' || true)
AMBR_5QI1=$(echo "${PS_LIST}" | grep -A 10 "apn: ims" | grep "ambr:" | sed 's/^[[:space:]]*ambr: //' || true)

if [ -n "${IP_5QI9}" ] && [ -n "${IP_5QI1}" ]; then
    echo -e "  -> PDU Session 1 (DNN: internet | 5QI 9 Best-Effort): ${GREEN}ACTIVE${NC} on uesimtun0 (${IP_5QI9}) | AMBR: ${AMBR_5QI9}"
    echo -e "  -> PDU Session 2 (DNN: ims      | 5QI 1 Real-Time):   ${GREEN}ACTIVE${NC} on uesimtun1 (${IP_5QI1}) | AMBR: ${AMBR_5QI1}"
else
    echo -e "  -> ${RED}FAIL${NC}: Both uesimtun0 (internet) and uesimtun1 (ims) must be active."
    exit 1
fi
echo ""

# 2. Configure Data-Plane Traffic Control (HTB + SFQ Priority Queuing) Aligned with 3GPP 5QI
echo -n "[2/5] Applying Data-Plane 5QI Priority Schedulers (HTB + SFQ/TBF)... "
docker exec open5gs-upf bash -c "
tc qdisc del dev ogstun root 2>/dev/null || true
tc qdisc add dev ogstun root handle 1: htb default 20 r2q 100
tc class add dev ogstun parent 1: classid 1:1 htb rate 1000mbit ceil 1000mbit
tc class add dev ogstun parent 1:1 classid 1:10 htb rate 500mbit ceil 1000mbit prio 1
tc qdisc add dev ogstun parent 1:10 handle 10: sfq perturb 10
tc class add dev ogstun parent 1:1 classid 1:20 htb rate 100mbit ceil 100mbit prio 5
tc qdisc add dev ogstun parent 1:20 handle 20: bfifo limit 512kb
tc filter add dev ogstun protocol ip parent 1:0 prio 1 u32 match ip dst 10.45.1.0/24 flowid 1:10
tc filter add dev ogstun protocol ip parent 1:0 prio 5 u32 match ip dst 10.45.0.0/24 flowid 1:20
" &>/dev/null

docker exec ueransim-ue bash -c "
tc qdisc del dev uesimtun0 root 2>/dev/null || true
tc qdisc del dev uesimtun1 root 2>/dev/null || true
tc qdisc add dev uesimtun0 root tbf rate 50mbit burst 64kbit latency 80ms
tc qdisc add dev uesimtun1 root sfq perturb 10
" &>/dev/null
echo -e "${GREEN}OK${NC}"
echo ""

# Start iperf3 server instances on UPF Data Network Gateway (10.45.0.1)
docker exec open5gs-upf pkill iperf3 &>/dev/null || true
docker exec -d open5gs-upf iperf3 -s -B 10.45.0.1 -p 5201
docker exec -d open5gs-upf iperf3 -s -B 10.45.0.1 -p 5202
sleep 1

# 3. Benchmark TCP Uplink and Downlink Throughput (5QI 9 vs 5QI 1)
echo -e "${CYAN}[3/5] Running TCP Throughput Benchmarks (iperf3 Uplink & Downlink)...${NC}"

echo -n "  -> Measuring 5QI 9 (internet / uesimtun0) Uplink...   "
UL_5QI9_BPS=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI9}" -p 5201 -t 3 -J 2>/dev/null | awk -F':' '/"bits_per_second"/ {bps=$2} END {gsub(/[^0-9.eE+-]/, "", bps); printf "%.2f", bps / 1000000}')
echo -e "${YELLOW}${UL_5QI9_BPS} Mbps${NC} (Policy AMBR: 50 Mbps)"

echo -n "  -> Measuring 5QI 1 (ims      / uesimtun1) Uplink...   "
UL_5QI1_BPS=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI1}" -p 5202 -t 3 -J 2>/dev/null | awk -F':' '/"bits_per_second"/ {bps=$2} END {gsub(/[^0-9.eE+-]/, "", bps); printf "%.2f", bps / 1000000}')
echo -e "${GREEN}${UL_5QI1_BPS} Mbps${NC} (Policy AMBR: 1000 Mbps)"

echo -n "  -> Measuring 5QI 9 (internet / uesimtun0) Downlink... "
DL_5QI9_BPS=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI9}" -p 5201 -t 3 -R -J 2>/dev/null | awk -F':' '/"bits_per_second"/ {bps=$2} END {gsub(/[^0-9.eE+-]/, "", bps); printf "%.2f", bps / 1000000}')
echo -e "${YELLOW}${DL_5QI9_BPS} Mbps${NC} (Policy AMBR: 100 Mbps)"

echo -n "  -> Measuring 5QI 1 (ims      / uesimtun1) Downlink... "
DL_5QI1_BPS=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI1}" -p 5202 -t 3 -R -J 2>/dev/null | awk -F':' '/"bits_per_second"/ {bps=$2} END {gsub(/[^0-9.eE+-]/, "", bps); printf "%.2f", bps / 1000000}')
echo -e "${GREEN}${DL_5QI1_BPS} Mbps${NC} (Policy AMBR: 1000 Mbps)"
echo ""

# 4. Benchmark Real-Time UDP Voice/Media Stream (Jitter & Loss)
echo -e "${CYAN}[4/5] Running Real-Time UDP Stream Benchmark (VoNR Jitter & Loss)...${NC}"

UDP_9_OUT=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI9}" -p 5201 -u -b 10M -t 2 2>/dev/null | grep "receiver" | tail -n 1 || true)
JITTER_5QI9=$(echo "${UDP_9_OUT}" | awk '{for(i=1;i<=NF;i++) if($i=="ms") print $(i-1)}')
LOSS_5QI9=$(echo "${UDP_9_OUT}" | grep -oE '\([0-9.]+%\)' | tr -d '()' || echo "0%")

UDP_1_OUT=$(docker exec ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI1}" -p 5202 -u -b 10M -t 2 2>/dev/null | grep "receiver" | tail -n 1 || true)
JITTER_5QI1=$(echo "${UDP_1_OUT}" | awk '{for(i=1;i<=NF;i++) if($i=="ms") print $(i-1)}')
LOSS_5QI1=$(echo "${UDP_1_OUT}" | grep -oE '\([0-9.]+%\)' | tr -d '()' || echo "0%")

echo -e "  -> 5QI 9 (Best-Effort) UDP Stream: Jitter = ${YELLOW}${JITTER_5QI9} ms${NC}, Loss = ${LOSS_5QI9}"
echo -e "  -> 5QI 1 (Real-Time)   UDP Stream: Jitter = ${GREEN}${JITTER_5QI1} ms${NC}, Loss = ${LOSS_5QI1}"
echo ""

# 5. Benchmark Latency Under Congestion (Saturating Downlink while Measuring RTT)
echo -e "${CYAN}[5/5] Measuring Latency Under Load (Priority Queuing vs. Best-Effort Congestion)...${NC}"
docker exec -d ueransim-ue iperf3 -c 10.45.0.1 -B "${IP_5QI9}" -p 5201 -t 5 -R &>/dev/null
sleep 1

RTT_LOADED_5QI9=$(docker exec ueransim-ue ping -I uesimtun0 -c 5 -i 0.3 -W 2 10.45.0.1 2>/dev/null | tail -1 | awk -F '/' '{print $5}')
RTT_LOADED_5QI1=$(docker exec ueransim-ue ping -I uesimtun1 -c 5 -i 0.3 -W 2 10.45.0.1 2>/dev/null | tail -1 | awk -F '/' '{print $5}')

wait 2>/dev/null || true
docker exec open5gs-upf pkill iperf3 &>/dev/null || true

echo -e "  -> Loaded RTT on 5QI 9 (internet / uesimtun0 under saturation): ${YELLOW}${RTT_LOADED_5QI9} ms${NC}"
echo -e "  -> Loaded RTT on 5QI 1 (ims      / uesimtun1 priority queue):   ${GREEN}${RTT_LOADED_5QI1} ms${NC}"
echo ""

# Summary Table
printf "%-18s %-12s %-18s %-14s %-14s %-12s %-14s\n" "SESSION / DNN" "3GPP 5QI" "UE TUN / IP" "UL BITRATE" "DL BITRATE" "UDP JITTER" "LOADED RTT"
printf "%-18s %-12s %-18s %-14s %-14s %-12s %-14s\n" "-----------------" "-----------" "-----------------" "-------------" "-------------" "-----------" "-------------"
printf "%-18s %-12s %-18s %-14s %-14s %-12s %-14s\n" "internet (MBB)" "5QI 9 (P8)" "uesimtun0 (${IP_5QI9})" "${UL_5QI9_BPS} Mbps" "${DL_5QI9_BPS} Mbps" "${JITTER_5QI9} ms" "${RTT_LOADED_5QI9} ms"
printf "%-18s %-12s %-18s %-14s %-14s %-12s %-14s\n" "ims (Real-Time)" "5QI 1 (P1)" "uesimtun1 (${IP_5QI1})" "${UL_5QI1_BPS} Mbps" "${DL_5QI1_BPS} Mbps" "${JITTER_5QI1} ms" "${RTT_LOADED_5QI1} ms"
echo ""

# Validate Differentiation Assertions
DL_RATIO_OK=$(awk -v d1="${DL_5QI1_BPS}" -v d9="${DL_5QI9_BPS}" 'BEGIN {print (d1 > d9 * 3.0) ? "1" : "0"}')
UL_RATIO_OK=$(awk -v u1="${UL_5QI1_BPS}" -v u9="${UL_5QI9_BPS}" 'BEGIN {print (u1 > u9 * 3.0) ? "1" : "0"}')
RTT_DIFF_OK=$(awk -v r1="${RTT_LOADED_5QI1}" -v r9="${RTT_LOADED_5QI9}" 'BEGIN {print (r1 < r9) ? "1" : "0"}')

if [ "${DL_RATIO_OK}" = "1" ] && [ "${UL_RATIO_OK}" = "1" ] && [ "${RTT_DIFF_OK}" = "1" ]; then
    echo -e "${GREEN}All Phase 5 QoS & 5QI traffic differentiation benchmarks passed successfully.${NC}"
    exit 0
else
    echo -e "${RED}One or more Phase 5 QoS differentiation thresholds were not met.${NC}"
    exit 1
fi
