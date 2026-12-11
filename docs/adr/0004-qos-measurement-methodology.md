# ADR-004: QoS Measurement Methodology and Experimental Records

* **Status**: Accepted
* **Date**: 2026-11-19
* **Author**: António Nascimento

---

## 1. Context

The QoS study compares the latency and jitter of two flows with different 5QIs ([ADR-002](0002-qos-differentiation-with-two-pdu-sessions.md)). Two properties of the toolchain constrain the method:

* the Session-AMBR is delivered to the UPF as a PFCP QoS Enforcement Rule (QER), but its enforcement has to be established by measurement;
* neither UERANSIM nor the Open5GS UPF schedules packets according to the 5QI, and the emulated links are not congested, so the two flows would show the same delay regardless of their 5QI.

A measurement in which traffic control limits each session to its own AMBR cannot distinguish the effect of the UPF from the effect of the traffic control, and is therefore not admissible.

---

## 2. Decision

The QoS evaluation (`scripts/benchmark_qos.sh`) consists of two separate experiments:

1. **Experiment A — Session-AMBR enforcement.** TCP throughput per session and direction, measured with `iperf3` without any traffic control. A rate limited near the AMBR indicates enforcement by the UPF.
2. **Experiment B — scheduling at a bottleneck.** A 20 Mbit/s downlink bottleneck is created with Linux `tc` (HTB) on the UPF interface `ogstun`, saturated by bulk TCP on the 5QI 9 session. Two disciplines are compared at the same rate: a single FIFO queue, and a priority discipline that serves the 5QI 7 session before the 5QI 9 session (lower priority level first, as in TS 23.501 clause 5.7.3.3). Latency is measured with ICMP and jitter with a 64 kbit/s UDP stream with 160-byte payloads.

Experiment B is an emulation of a 5QI-aware scheduler and is reported as such.

The following rules apply to all measurements:

* each measurement is repeated three times and reported as mean ± sample standard deviation;
* the raw outputs (`iperf3` JSON, `ping` output, `tc -s` statistics) are stored in `results/qos/<UTC timestamp>/`, and the summary tables are generated from them by `scripts/summarize_qos.py`;
* each `iperf3` execution has a time limit and up to three attempts; failed attempts are recorded in `retries.txt` and the run is reported as failed if a measurement is missing;
* TCP on the 5QI 7 session is paced at 200 Mbit/s, because unpaced traffic close to 1 Gbit/s saturates the simulated radio link of UERANSIM and causes a radio link failure.

---

## 3. Consequences

* Session-AMBR enforcement and scheduling are evaluated independently.
* Every value in the documentation can be traced to a stored record.
* The upper limit of the 5QI 7 session (1 Gbit/s) is not measured.
* Results from Experiment B characterise the scheduling discipline, not the Open5GS or UERANSIM implementations.
