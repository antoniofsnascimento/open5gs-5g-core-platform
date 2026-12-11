"""Builds the comparison tables of the QoS benchmark from the raw iperf3/ping files.

Usage: python3 -I scripts/summarize_qos.py results/qos/<timestamp>
"""

import json
import re
import statistics
import sys
from pathlib import Path

SESSIONS = (("internet", "5QI 9"), ("ims", "5QI 7"))
PING_SUMMARY = re.compile(r"= ([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+) ms")
PING_LOSS = re.compile(r"([\d.]+)% packet loss")


def main() -> None:
    results_dir = Path(sys.argv[1])
    print_ambr_table(results_dir)
    print_bottleneck_table(results_dir)


def print_ambr_table(results_dir: Path) -> None:
    print("### Experiment A - TCP throughput without tc (Mbit/s)\n")
    print("| Session | Provisioned AMBR (UL / DL) | iperf3 pacing | Uplink | Downlink |")
    print("|---|---|---|---|---|")
    provisioned = {"internet": "50 / 100 Mbit/s", "ims": "1 / 1 Gbit/s"}
    pacing = {"internet": "none", "ims": "200 Mbit/s"}
    for session, five_qi in SESSIONS:
        uplink = tcp_rates(results_dir, f"A_{session}_ul_run*.json")
        downlink = tcp_rates(results_dir, f"A_{session}_dl_run*.json")
        print(f"| {session} ({five_qi}) | {provisioned[session]} | {pacing[session]} | {format_stats(uplink)} | {format_stats(downlink)} |")
    print()


def print_bottleneck_table(results_dir: Path) -> None:
    print("### Experiment B - downlink bottleneck under bulk TCP load on the internet session\n")
    print("| Scheduler | Session | Ping RTT avg (ms) | Ping loss (%) | UDP jitter (ms) | UDP loss (%) | Bulk TCP (Mbit/s) |")
    print("|---|---|---|---|---|---|---|")
    for scheduler in ("fifo", "priority"):
        bulk = tcp_rates(results_dir, f"B_{scheduler}_run*_bulk_internet.json")
        for session, five_qi in SESSIONS:
            rtt, ping_loss = ping_stats(results_dir, f"B_{scheduler}_run*_ping_{session}.txt")
            jitter, udp_loss = udp_stats(results_dir, f"B_{scheduler}_run*_udp_{session}.json")
            bulk_cell = format_stats(bulk) if session == "internet" else "-"
            print(f"| {scheduler} | {session} ({five_qi}) | {format_stats(rtt)} | {format_stats(ping_loss)} "
                  f"| {format_stats(jitter)} | {format_stats(udp_loss)} | {bulk_cell} |")
    print()


def tcp_rates(results_dir: Path, pattern: str) -> list[float]:
    rates = []
    for path in sorted(results_dir.glob(pattern)):
        received = json.loads(path.read_text()).get("end", {}).get("sum_received")
        if received:  # failed runs are listed in retries.txt and left out here
            rates.append(received["bits_per_second"] / 1e6)
    return rates


def udp_stats(results_dir: Path, pattern: str) -> tuple[list[float], list[float]]:
    jitters, losses = [], []
    for path in sorted(results_dir.glob(pattern)):
        summary = json.loads(path.read_text()).get("end", {}).get("sum")
        if summary and "jitter_ms" in summary:
            jitters.append(summary["jitter_ms"])
            losses.append(summary["lost_percent"])
    return jitters, losses


def ping_stats(results_dir: Path, pattern: str) -> tuple[list[float], list[float]]:
    averages, losses = [], []
    for path in sorted(results_dir.glob(pattern)):
        text = path.read_text()
        summary = PING_SUMMARY.search(text)
        if summary:
            averages.append(float(summary.group(2)))
        loss = PING_LOSS.search(text)
        if loss:
            losses.append(float(loss.group(1)))
    return averages, losses


def format_stats(values: list[float]) -> str:
    if not values:
        return "n/a"
    mean = statistics.mean(values)
    deviation = statistics.stdev(values) if len(values) > 1 else 0.0
    return f"{mean:.2f} ± {deviation:.2f} (n={len(values)})"


if __name__ == "__main__":
    main()
