# 5G Standalone (SA) Quality of Service (QoS): 5QI 9 vs 5QI 7

---

## 1. 3GPP 5G QoS Architecture (TS 23.501 § 5.7)

Unlike 4G LTE/EPC—which relies on EPS Bearers as the finest granularity of Quality of Service—the 5G Standalone (5G SA) system introduces a flow-based **QoS Flow** model.

### 1.1 Fundamental 3GPP QoS Constructs

* **QoS Flow & QFI (QoS Flow Identifier)**:
  The finest granularity of QoS differentiation within a PDU Session. Every user-plane packet traversing the **N3 (GTP-U)** interface between the gNodeB and UPF carries a 6-bit **QFI** inside the GTP-U **PDU Session Container Extension Header** (3GPP TS 38.415).
* **5QI (5G QoS Identifier)**:
  A scalar pointer indexing standardized 3GPP QoS characteristics:
  * **Resource Type**: Non-GBR (Non-Guaranteed Bit Rate), GBR (Guaranteed Bit Rate), or Delay-Critical GBR.
  * **Default Priority Level**: Lower numeric values indicate higher scheduling priority across the NG-RAN and UPF.
  * **Packet Delay Budget (PDB)**: Upper bound for end-to-end packet delay between UE and UPF.
  * **Packet Error Rate (PER)**: Upper bound for non-congestion packet losses.
* **ARP (Allocation and Retention Priority)**:
  Determines admission control and preemption order during radio or core resource contention:
  * `Priority Level` (1 to 15, where 1 is highest priority).
  * `Pre-emption Capability` (`Enabled` / `Disabled`): Ability to preempt lower-priority flows.
  * `Pre-emption Vulnerability` (`Enabled` / `Disabled`): Susceptibility to being dropped by higher-priority flows.
* **Session-AMBR (Aggregate Maximum Bit Rate)**:
  Limits the aggregate bit rate across all Non-GBR QoS flows of a specific PDU Session, enforced via **N4 PFCP QoS Enforcement Rules (QER)** on the UPF and NAS Session Management rules on the UE.

---

## 2. Implemented Dual-Session 5QI Topology

UERANSIM v3.2.6 does not support network-initiated `PDU Session Modification`; a dedicated QoS flow (PCC rule) therefore cannot be added to an existing session. The platform uses **two PDU sessions on two DNNs** ([ADR-002](adr/0002-qos-differentiation-with-two-pdu-sessions.md)), each with its own **default** QoS flow (QFI 1), 5QI, ARP and Session-AMBR:

* `internet` -> `uesimtun0`, pool `10.45.0.0/24`: **5QI 9**, the "video / buffered streaming, TCP-based" class.
* `ims` -> `uesimtun1`, pool `10.45.1.0/24`: **5QI 7**, the "voice / live video / interactive gaming" Non-GBR class.

5QI 7 is used for voice instead of 5QI 1 because the 5QI of a default QoS flow is taken from the subscription, and TS 23.501 V17.9.0 clause 5.7.2.7 states that "The subscribed default 5QI value shall be a Non-GBR 5QI from the standardized value range." 5QI 1 is a GBR value; as a default 5QI it would contradict the specification, and the NGAP request would carry a GBR 5QI without GBR QoS Flow Information.

```
+---------------------------------------------------------------------------------------------------+
|                                   UERANSIM UE (imsi-999700000000001)                              |
|  +-------------------------------------------+     +-------------------------------------------+  |
|  | PDU Session 1: uesimtun0 (10.45.0.0/24)   |     | PDU Session 2: uesimtun1 (10.45.1.0/24)   |  |
|  |  • DNN: internet                          |     |  • DNN: ims                               |  |
|  |  • 5QI 9 (Non-GBR, PDB 300 ms, PER 1e-6)  |     |  • 5QI 7 (Non-GBR, PDB 100 ms, PER 1e-3)  |  |
|  |  • ARP 8, may be pre-empted               |     |  • ARP 1, may pre-empt, not pre-emptable  |  |
|  |  • Session-AMBR 50 Mbit/s UL / 100 DL     |     |  • Session-AMBR 1 Gbit/s UL / 1 Gbit/s DL |  |
|  +---------------------+---------------------+     +---------------------+---------------------+  |
+------------------------|-------------------------------------------------|------------------------+
                         | N3 GTP-U tunnel 1                               | N3 GTP-U tunnel 2
                         v                                                 v
+---------------------------------------------------------------------------------------------------+
|                              Open5GS UPF (10.5.0.40, ogstun 10.45.0.1)                            |
|  • PFCP QER per session (MBR = Session-AMBR)                                                       |
|  • No 5QI-based scheduling. For Experiment B, tc on ogstun egress emulates it (Section 4)          |
+---------------------------------------------------------------------------------------------------+
```

### 2.1 Standardized 5QI Characteristics (TS 23.501 V17.9.0, Table 5.7.4-1)

| Attribute | Session 1 (`internet`) | Session 2 (`ims`) |
|---|---|---|
| **5QI** | **9** | **7** |
| **Resource type** | Non-GBR | Non-GBR |
| **Default priority level** | 90 | 70 |
| **Packet Delay Budget** | 300 ms | 100 ms |
| **Packet Error Rate** | 10^-6 | 10^-3 |
| **Example services (table)** | Video (buffered streaming), TCP-based (www, e-mail, chat, ftp, p2p, progressive video) | Voice, video (live streaming), interactive gaming |
| **ARP priority level** (subscription) | 8 | 1 |
| **ARP pre-emption capability / vulnerability** | shall not trigger / pre-emptable | may trigger / not pre-emptable |
| **Session-AMBR UL / DL** | 50 / 100 Mbit/s | 1 / 1 Gbit/s |

5QI 7 has a higher priority (lower number) than 5QI 9, and its smaller PDB and larger PER suit real-time media that prefer late loss to late delivery.

---

## 3. Wire-Level Signaling Dissection (`captures/5g_sa_qos_differentiation.pcap`)

Recorded 2026-11-19 at 16:46:30 UTC with `./scripts/capture_traffic.sh 5g_sa_qos_differentiation.pcap` (714 frames, 13.4 s). gNodeB 2 was stopped during the capture, so the UE attached through gNodeB 1 (`NGSetup` frames 66/68).

### 3.1 N4 PFCP QoS Enforcement Rules (SMF -> UPF)

| Frame | PFCP message | Network Instance | UE IPv4 | QER UL MBR (kbit/s) | QER DL MBR (kbit/s) |
|---|---|---|---|---|---|
| `475` | Session Establishment Request | `internet` | `10.45.0.5` | `50000` | `100000` |
| `477` | Session Establishment Request | `ims` | `10.45.1.5` | `1000000` | `1000000` |

### 3.2 N2 NGAP PDU Session Resource Setup (AMF -> gNodeB)

| NGAP field | Frame 503 (`internet`) | Frame 506 (`ims`) |
|---|---|---|
| `pDUSessionID` | `1` | `2` |
| `qosFlowIdentifier` | `1` | `1` |
| `qosCharacteristics` | `nonDynamic5QI` | `nonDynamic5QI` |
| `fiveQI` | **`9`** | **`7`** |
| `priorityLevelARP` | `8` | `1` |
| `pre-emptionCapability` | `shall-not-trigger-pre-emption` | `may-trigger-pre-emption` |
| `pre-emptionVulnerability` | `pre-emptable` | `not-pre-emptable` |
| `pDUSessionAggregateMaximumBitRateDL / UL` | `100000000` / `50000000` bit/s | `1000000000` / `1000000000` bit/s |
| UL tunnel (UPF TEID) | `0x0000da4a` | `0x00003855` |
| DL tunnel (gNB TEID, frames 511 / 538) | `0x00000001` | `0x00000002` |

### 3.3 N3 GTP-U Tunnel Separation (gNodeB <-> UPF)

| Session | Frames | Outer endpoints | Uplink TEID | Downlink TEID | Inner IPv4 flow | QFI |
|---|---|---|---|---|---|---|
| `internet` (5QI 9) | `596 - 632` | `10.5.0.100` <-> `10.5.0.40` | `0x0000da4a` | `0x00000001` | `10.45.0.5` <-> `10.45.0.1` | 1 |
| `ims` (5QI 7) | `635 - 701` | `10.5.0.100` <-> `10.5.0.40` | `0x00003855` | `0x00000002` | `10.45.1.5` <-> `10.45.0.1` | 1 |

Both sessions use QFI 1, because each carries only its default QoS flow. The two sessions are separated by the TEID, not by the QFI.

---

## 4. Experimental Method and Results (`scripts/benchmark_qos.sh`)

### 4.1 What the Emulator Does and Does Not Do

* **Open5GS UPF** receives the Session-AMBR as a PFCP QER (MBR) per session. Experiment A determines whether it is enforced.
* **No component schedules packets by 5QI.** UERANSIM has no radio scheduler, and the UPF forwards packets in arrival order. The 5QI is signalled (Section 3) but does not change how packets are treated.
* To show what 5QI-aware scheduling *would* change, Experiment B builds a shared downlink bottleneck with Linux `tc` on the UPF `ogstun` egress and compares two queue disciplines at the same link rate. The `tc` filter classifies by destination subnet, i.e. by PDU session; this matches the 5QI only because each session carries a single QoS flow. This is an emulation of a scheduler, not a measurement of Open5GS or UERANSIM behaviour.

A measurement in which `tc` limits each session to its own AMBR would not distinguish the policing of the UPF from the effect of `tc`; the two questions are therefore addressed by separate experiments ([ADR-004](adr/0004-qos-measurement-methodology.md)).

### 4.2 Procedure

Run on 2026-11-19 from 16:53 UTC (Docker Desktop, Apple Silicon, LinuxKit 6.10.14) with `./scripts/benchmark_qos.sh`. Each measurement was repeated 3 times; tables show mean ± standard deviation. Raw iperf3 JSON, ping output, `tc -s` statistics and the generated `summary.md` are in [`results/qos/20261119T165329Z/`](../results/qos/20261119T165329Z/). No measurement required a second attempt.

* **Experiment A — Session-AMBR enforcement.** No traffic control is applied. iperf3 TCP, 5 s per run, UE -> UPF (UL) and UPF -> UE (DL, `-R`), server on `10.45.0.1` inside the UPF container. The `ims` runs are paced at 200 Mbit/s: unpaced TCP towards its 1 Gbit/s AMBR saturates the simulated UE-gNB link and UERANSIM declares a radio link failure (see `docs/troubleshooting.md`, item 7).
* **Experiment B — 5QI-aware scheduling at a bottleneck.** Downlink bottleneck of 20 Mbit/s on `ogstun`:
  * `fifo`: HTB 20 Mbit/s with one `bfifo` queue (256 kB) shared by both sessions.
  * `priority`: same HTB rate; class `prio 1` + SFQ for `10.45.1.0/24` (`ims`, 5QI 7, priority level 70) and class `prio 5` + `bfifo` 256 kB for `10.45.0.0/24` (`internet`, 5QI 9, priority level 90).
  * In each run, a 16 s bulk TCP download on `internet` fills the bottleneck. After 3 s, 20 pings (0.2 s interval) are sent on each session in parallel, followed by a 6 s, 64 kbit/s UDP stream with 160-byte payloads (G.711-like voice) on each session, downlink.

### 4.3 Experiment A — TCP Throughput Without `tc` (Mbit/s)

| Session | Provisioned Session-AMBR (UL / DL) | iperf3 pacing | Uplink | Downlink |
|---|---|---|---|---|
| `internet` (5QI 9) | 50 / 100 Mbit/s | none | 56.77 ± 0.37 | 113.85 ± 0.79 |
| `ims` (5QI 7) | 1 / 1 Gbit/s | 200 Mbit/s | 198.51 ± 0.05 | 201.65 ± 0.01 |

Interpretation:
* The `internet` session is limited in both directions at about **1.14 × its Session-AMBR** (56.8 / 50 and 113.9 / 100). The UPF therefore polices the QER MBR, although the measured TCP goodput, which excludes the IP, TCP and GTP-U headers, exceeds the configured value by about 14 %. The origin of this excess (burst tolerance of the policer or byte accounting) was not determined.
* The `ims` session reaches its 200 Mbit/s pacing rate, as expected for a 1 Gbit/s AMBR. Its upper limit cannot be measured, because the simulated radio link fails at lower rates.

### 4.4 Experiment B — Latency and Jitter Under Load

| Scheduler | Session | Ping RTT avg (ms) | Ping RTT max over 3 runs (ms) | UDP jitter (ms) | UDP loss (%) | Bulk TCP (Mbit/s) |
|---|---|---|---|---|---|---|
| `fifo` | `internet` (5QI 9) | 57.86 ± 13.92 | 86.3 | 10.13 ± 1.07 | 0.00 | 18.56 ± 0.03 |
| `fifo` | `ims` (5QI 7) | 58.34 ± 14.72 | 88.9 | 10.08 ± 1.02 | 0.00 | - |
| `priority` | `internet` (5QI 9) | 65.33 ± 14.88 | 89.7 | 10.29 ± 1.35 | 0.00 | 18.76 ± 0.10 |
| `priority` | `ims` (5QI 7) | **1.39 ± 0.07** | **4.95** | **0.32 ± 0.02** | 0.00 | - |

The RTT maxima come from the `rtt min/avg/max/mdev` line of each raw ping file. The baseline RTT without load is about 1–2 ms (ICMP pings in `5g_sa_qos_differentiation.pcap` and in `verify_attach.sh`).

Interpretation:
1. **Without QoS-aware scheduling, both sessions experience the same queueing delay.** The bulk download keeps the shared 256 kB buffer occupied (256 kB at 20 Mbit/s is about 105 ms of queue), so the voice-like flow sees ~58 ms RTT on average, up to 89 ms, and ~10 ms of jitter. That is close to the 100 ms Packet Delay Budget of 5QI 7, and a jitter of this magnitude would require a large de-jitter buffer in a voice call.
2. **With priority scheduling, the 5QI 7 session is isolated from the congestion.** RTT drops to 1.4 ms (about the unloaded value) and jitter to 0.3 ms, while the 5QI 9 session keeps its queueing delay (~65 ms) and its bulk throughput (18.8 vs 18.6 Mbit/s). Because the voice stream uses only 64 kbit/s, serving it first has a negligible effect on the best-effort traffic.
3. **Neither scheduler loses packets** at these rates: the difference is in delay and jitter, not loss.
4. These conclusions are about the scheduling discipline that the 5QI asks for, reproduced with `tc`. They are not evidence that Open5GS or UERANSIM implement it.

### 4.5 Reproduction

A second, independent run executed by `scripts/run_all_verifications.sh` at 16:59 UTC ([`results/qos/20261119T165912Z/`](../results/qos/20261119T165912Z/)) gave the same picture: `internet` capped at 55.94 ± 0.72 UL / 114.26 ± 2.23 DL Mbit/s; with FIFO the 5QI 7 session had 58.54 ± 17.03 ms RTT and 8.10 ± 3.04 ms jitter; with priority 1.29 ± 0.07 ms RTT and 0.28 ± 0.05 ms jitter.

---

## 5. Wireshark Display Filters for 5G QoS Inspection

```bash
open -a Wireshark captures/5g_sa_qos_differentiation.pcap
```

| Inspection Objective | Wireshark Display Filter |
|---|---|
| **Compare 5QI values in NGAP** | `ngap.fiveQI == 7 \|\| ngap.fiveQI == 9` |
| **Session-AMBR in NGAP** | `ngap.pDUSessionAggregateMaximumBitRateDL` |
| **ARP priority & pre-emption** | `ngap.priorityLevelARP` |
| **PFCP QER bitrate rules** | `pfcp.msg_type == 50 && pfcp.ul_mbr` |
| **`internet` (5QI 9) user plane** | `gtp && ip.addr == 10.45.0.5` |
| **`ims` (5QI 7) user plane** | `gtp && ip.addr == 10.45.1.5` |
