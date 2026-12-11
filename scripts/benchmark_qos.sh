#!/usr/bin/env bash
# QoS benchmark for the two PDU sessions (Phase 5).
#
# Session "internet" (uesimtun0) uses 5QI 9 and session "ims" (uesimtun1) uses 5QI 7.
# Neither UERANSIM nor the Open5GS UPF schedules packets by 5QI, so the benchmark
# separates two questions instead of mixing them:
#   A. Is the Session-AMBR sent in PFCP/NGAP actually enforced? (no tc at all)
#   B. What does 5QI-aware priority scheduling change at a shared bottleneck?
#      The bottleneck and the scheduler are emulated with tc on the UPF downlink
#      (ogstun), and compared against a plain FIFO bottleneck of the same rate.
# Every run is repeated and the raw iperf3/ping output is kept under results/qos/.

set -euo pipefail

UE_CONTAINER="ueransim-ue"
UPF_CONTAINER="open5gs-upf"
UE_CLI_NAME="imsi-999700000000001"
UPF_GATEWAY="10.45.0.1"
REPETITIONS="${QOS_REPETITIONS:-3}"
# Unpaced TCP near 1 Gbit/s saturates the simulated UE-gNB link (RLS) and UERANSIM
# declares a radio link failure, so the ims session (AMBR 1 Gbit/s) is paced well below it.
IMS_TCP_PACING="200M"
BOTTLENECK_RATE="20mbit"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)/results/qos/$(date -u +%Y%m%dT%H%M%SZ)"

main() {
    echo "5G SA Phase 5 - QoS benchmark (5QI 9 vs 5QI 7)"
    mkdir -p "${RESULTS_DIR}"
    resolve_session_addresses
    trap cleanup_traffic_control EXIT

    cleanup_traffic_control
    start_iperf_servers
    ensure_sessions_alive
    run_ambr_experiment

    ensure_sessions_alive
    run_bottleneck_experiment "fifo"
    ensure_sessions_alive
    run_bottleneck_experiment "priority"

    write_summary
    echo "Raw results and summary: ${RESULTS_DIR}"
    if grep -Fqs "gave up" "${RESULTS_DIR}/retries.txt"; then
        echo "FAIL: some measurements are missing (see retries.txt)." >&2
        exit 1
    fi
}

resolve_session_addresses() {
    INTERNET_IP="$(tun_address uesimtun0)"
    IMS_IP="$(tun_address uesimtun1)"
    if [ -z "${INTERNET_IP}" ] || [ -z "${IMS_IP}" ]; then
        echo "FAIL: uesimtun0 (internet) and uesimtun1 (ims) must both be up." >&2
        exit 1
    fi
    docker exec "${UE_CONTAINER}" nr-cli "${UE_CLI_NAME}" --exec "ps-list" > "${RESULTS_DIR}/ps-list.txt"
    echo "[1/4] Sessions: internet ${INTERNET_IP} (uesimtun0), ims ${IMS_IP} (uesimtun1)"
}

# A radio link failure leaves the UE CM-CONNECTED with only one session's user plane
# restored, so both sessions are pinged before each experiment and the UE is
# re-attached if one of them is dead. Every recovery is logged.
ensure_sessions_alive() {
    if session_responds uesimtun0 && session_responds uesimtun1; then
        return 0
    fi
    echo "user plane down before an experiment, UE restarted" >> "${RESULTS_DIR}/retries.txt"
    docker restart "${UE_CONTAINER}" >/dev/null
    local attempt
    for attempt in $(seq 1 30); do
        sleep 1
        if session_responds uesimtun0 && session_responds uesimtun1; then
            resolve_session_addresses
            return 0
        fi
    done
    echo "FAIL: PDU sessions did not recover after restarting the UE." >&2
    exit 1
}

session_responds() {
    docker exec "${UE_CONTAINER}" ping -I "$1" -c 1 -W 2 "${UPF_GATEWAY}" &>/dev/null
}

tun_address() {
    docker exec "${UE_CONTAINER}" ip -4 addr show "$1" 2>/dev/null \
        | awk '/inet / {split($2, address, "/"); print address[1]}'
}

start_iperf_servers() {
    docker exec "${UPF_CONTAINER}" pkill iperf3 &>/dev/null || true
    local port
    for port in 5201 5202 5203; do
        docker exec -d "${UPF_CONTAINER}" iperf3 -s -B "${UPF_GATEWAY}" -p "${port}"
    done
    sleep 1
}

# Experiment A: TCP throughput per session and direction, with no tc anywhere.
run_ambr_experiment() {
    echo "[2/4] Experiment A - Session-AMBR enforcement (no tc, ${REPETITIONS} runs x 5 s)"
    local run
    for run in $(seq 1 "${REPETITIONS}"); do
        run_tcp_throughput "internet" "${INTERNET_IP}" "ul" "${run}"
        run_tcp_throughput "internet" "${INTERNET_IP}" "dl" "${run}"
        run_tcp_throughput "ims" "${IMS_IP}" "ul" "${run}" -b "${IMS_TCP_PACING}"
        run_tcp_throughput "ims" "${IMS_IP}" "dl" "${run}" -b "${IMS_TCP_PACING}"
    done
}

run_tcp_throughput() {
    local session="$1" source_ip="$2" direction="$3" run="$4"
    shift 4
    local reverse_flag=("$@")
    [ "${direction}" = "dl" ] && reverse_flag+=(-R)
    run_iperf "${RESULTS_DIR}/A_${session}_${direction}_run${run}.json" 5201 \
        -B "${source_ip}" -t 5 ${reverse_flag[@]+"${reverse_flag[@]}"}
}

# Experiment B: bulk TCP download on the internet session saturates a shared
# downlink bottleneck while latency (ping) and voice-like UDP jitter are measured
# on both sessions.
run_bottleneck_experiment() {
    local scheduler="$1"
    echo "[3/4] Experiment B - ${BOTTLENECK_RATE} downlink bottleneck, scheduler: ${scheduler}"
    apply_bottleneck "${scheduler}"
    local run
    for run in $(seq 1 "${REPETITIONS}"); do
        measure_under_load "${scheduler}" "${run}"
    done
    cleanup_traffic_control
}

apply_bottleneck() {
    local scheduler="$1"
    if [ "${scheduler}" = "fifo" ]; then
        # One queue for everybody: what a scheduler without QoS awareness does.
        docker exec "${UPF_CONTAINER}" sh -c "
            tc qdisc add dev ogstun root handle 1: htb default 1 r2q 100
            tc class add dev ogstun parent 1: classid 1:1 htb rate ${BOTTLENECK_RATE} ceil ${BOTTLENECK_RATE}
            tc qdisc add dev ogstun parent 1:1 handle 10: bfifo limit 256kb"
    else
        # Same link rate, but 5QI 7 (priority level 70) is served before 5QI 9 (level 90).
        docker exec "${UPF_CONTAINER}" sh -c "
            tc qdisc add dev ogstun root handle 1: htb default 20 r2q 100
            tc class add dev ogstun parent 1: classid 1:1 htb rate ${BOTTLENECK_RATE} ceil ${BOTTLENECK_RATE}
            tc class add dev ogstun parent 1:1 classid 1:10 htb rate 2mbit ceil ${BOTTLENECK_RATE} prio 1
            tc class add dev ogstun parent 1:1 classid 1:20 htb rate 18mbit ceil ${BOTTLENECK_RATE} prio 5
            tc qdisc add dev ogstun parent 1:10 handle 10: sfq perturb 10
            tc qdisc add dev ogstun parent 1:20 handle 20: bfifo limit 256kb
            tc filter add dev ogstun protocol ip parent 1:0 prio 1 u32 match ip dst 10.45.1.0/24 flowid 1:10
            tc filter add dev ogstun protocol ip parent 1:0 prio 5 u32 match ip dst 10.45.0.0/24 flowid 1:20"
    fi
    docker exec "${UPF_CONTAINER}" tc -s qdisc show dev ogstun > "${RESULTS_DIR}/B_${scheduler}_tc.txt"
}

measure_under_load() {
    local scheduler="$1" run="$2"
    local prefix="${RESULTS_DIR}/B_${scheduler}_run${run}"

    run_iperf "${prefix}_bulk_internet.json" 5201 -B "${INTERNET_IP}" -t 16 -R &
    local bulk_pid=$!
    sleep 3

    docker exec "${UE_CONTAINER}" ping -I uesimtun0 -c 20 -i 0.2 "${UPF_GATEWAY}" > "${prefix}_ping_internet.txt" &
    docker exec "${UE_CONTAINER}" ping -I uesimtun1 -c 20 -i 0.2 "${UPF_GATEWAY}" > "${prefix}_ping_ims.txt"
    wait_for_children_except "${bulk_pid}"

    # 64 kbit/s with 160-byte payloads approximates a G.711-like voice stream.
    run_iperf "${prefix}_udp_internet.json" 5202 -B "${INTERNET_IP}" -u -b 64k -l 160 -t 6 -R &
    run_iperf "${prefix}_udp_ims.json" 5203 -B "${IMS_IP}" -u -b 64k -l 160 -t 6 -R
    wait
}

# iperf3 3.9 can hang forever when a control packet is lost, so every run has a
# hard timeout and up to 3 attempts. Retries are logged so they stay visible.
run_iperf() {
    local output_file="$1" port="$2"
    shift 2
    local attempt
    for attempt in 1 2 3; do
        if docker exec "${UE_CONTAINER}" timeout 30 iperf3 -c "${UPF_GATEWAY}" -p "${port}" \
            --connect-timeout 3000 -J "$@" > "${output_file}" 2>/dev/null; then
            # TCP reports carry "sum_received", UDP reports carry "jitter_ms"
            grep -Eq '"sum_received"|"jitter_ms"' "${output_file}" && return 0
        fi
        echo "$(basename "${output_file}"): attempt ${attempt} failed, restarting server on port ${port}" >> "${RESULTS_DIR}/retries.txt"
        restart_iperf_server "${port}"
    done
    echo "$(basename "${output_file}"): gave up after 3 attempts" >> "${RESULTS_DIR}/retries.txt"
}

restart_iperf_server() {
    local port="$1"
    docker exec "${UPF_CONTAINER}" pkill -f "iperf3 -s -B ${UPF_GATEWAY} -p ${port}" &>/dev/null || true
    docker exec -d "${UPF_CONTAINER}" iperf3 -s -B "${UPF_GATEWAY}" -p "${port}"
    sleep 1
}

wait_for_children_except() {
    local excluded_pid="$1" child_pid
    for child_pid in $(jobs -p); do
        [ "${child_pid}" = "${excluded_pid}" ] || wait "${child_pid}"
    done
}

cleanup_traffic_control() {
    docker exec "${UPF_CONTAINER}" tc qdisc del dev ogstun root &>/dev/null || true
    docker exec "${UE_CONTAINER}" tc qdisc del dev uesimtun0 root &>/dev/null || true
    docker exec "${UE_CONTAINER}" tc qdisc del dev uesimtun1 root &>/dev/null || true
}

write_summary() {
    echo "[4/4] Summary (mean ± standard deviation over ${REPETITIONS} runs)"
    python3 -I "${SCRIPT_DIR}/summarize_qos.py" "${RESULTS_DIR}" | tee "${RESULTS_DIR}/summary.md"
    docker exec "${UPF_CONTAINER}" pkill iperf3 &>/dev/null || true
}

main "$@"
