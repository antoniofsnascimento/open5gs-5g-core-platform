# 5G Standalone (SA) Platform — Consolidated End-to-End Evaluation & Demonstration Report

---

## 1. Executive Summary

This report consolidates the architectural validation, protocol dissection, Quality of Service (QoS) benchmarking, multi-cell mobility testing, and cryptographic auditing of the containerized **5G Standalone (3GPP Option 2, Release 16/17)** platform built with **Open5GS v2.7.0** and **UERANSIM v3.2.6**.

Across 14 orchestrated microservices on the dedicated `5g_sa_net` (`10.5.0.0/16`) bridge network, all control-plane (N1, N2, N4, SBI HTTP/2) and user-plane (N3 GTP-U, N6 IPv4) procedures have been verified against 3GPP specifications and validated through automated test suites and wire-level `.pcap` traces.

---

## 2. 3GPP Release 16/17 Interface & Protocol Conformance Matrix

| 3GPP Interface | Endpoints | Transport & Protocol Stack | 3GPP Specification | Validated Procedures & Artifacts | Status |
|---|---|---|---|---|---|
| **N1 (NAS-5GS)** | `ueransim-ue` $\leftrightarrow$ `open5gs-amf` | 5GMM / 5GSM over RRC & NGAP | TS 24.501 | Initial Registration (SUCI), 5G-AKA Auth, Security Mode (`128-5G-IA2`/`5G-EA0`), Dual PDU Session Setup, `Service Request` | **VERIFIED** |
| **N2 (NGAP)** | `ueransim-gnb` / `gnb2` $\leftrightarrow$ `open5gs-amf` | NGAP over SCTP (`38412`, PPID 60) | TS 38.413 | `NGSetup`, `InitialUEMessage`, `InitialContextSetup`, `PDUSessionResourceSetup`, `UEContextRelease` | **VERIFIED** |
| **N3 (User Plane)**| `ueransim-gnb` / `gnb2` $\leftrightarrow$ `open5gs-upf` | GTP-U v1 over UDP (`2152`) | TS 29.281, TS 38.415 | Bidirectional IPv4 user encapsulation, QFI extension headers, dynamic DL TEID switchover across gNodeBs | **VERIFIED** |
| **N4 (PFCP)** | `open5gs-smf` $\leftrightarrow$ `open5gs-upf` | PFCP over UDP (`8805`) | TS 29.244 | Association Setup, Heartbeat, Session Establishment (`PDR`, `FAR`, `QER` MBR policing), Session Modification (`BUFF`/Switchover) | **VERIFIED** |
| **N6 (Data Net)** | `open5gs-upf` (`ogstun`) $\leftrightarrow$ Data Network | IPv4 (`10.45.0.0/24`, `10.45.1.0/24`) | TS 23.501 | Dual-subnet TUN routing, HTB + SFQ/TBF kernel traffic scheduling, `iperf3` & ICMP termination | **VERIFIED** |
| **SBI (SBA Bus)** | `NRF`, `AMF`, `SMF`, `AUSF`, `UDM`, `UDR`, `PCF`, `BSF` | HTTP/2 Cleartext (`h2c`, TCP `7777`) + JSON | TS 29.500, TS 29.518, TS 29.509 | NF Registration/Discovery, `Nausf_UEAuthentication`, `Nudm_UEAU`, `Nudm_SDM`, `Nsmf_PDUSession`, `Npcf_SMPolicyControl` | **VERIFIED** |

---

## 3. Consolidated Quantitative & Experimental Results

### 3.1 End-to-End Platform KPI Summary

| Evaluation Domain | Evaluated Metric / Test Case | Measured Value / Outcome | Verification Script |
|---|---|---|---|
| **Infrastructure** | Active Microservice Containers | `14 / 14 Running` (10 5GC NFs + MongoDB + WebUI + 2 gNBs + UE) | `validate_environment.sh` |
| **Radio Attach** | N2 SCTP Association & 5G-AKA Registration | `MM-REGISTERED/NORMAL-SERVICE` (< 1.5 s cold attach) | `verify_attach.sh` |
| **Baseline Data Plane** | User-Plane ICMP Echo RTT (UE $\leftrightarrow$ UPF via N3 GTP-U) | `1.08 - 1.55 ms` (0% packet loss) | `verify_attach.sh` |
| **QoS — 5QI 9 (`internet`)** | Best-Effort MBB (Policy AMBR: `50M UL / 100M DL`, ARP Prio 8) | **`47.50 Mbps` UL / `93.22 Mbps` DL** (Loaded RTT: `17.616 ms`) | `benchmark_qos.sh` |
| **QoS — 5QI 1 (`ims`)** | Real-Time Voice/Media (Policy AMBR: `1G UL / 1G DL`, ARP Prio 1) | **`877.60 Mbps` UL / `954.25 Mbps` DL** (Loaded RTT: **`0.906 ms`**) | `benchmark_qos.sh` |
| **QoS Differentiation** | 5QI 1 vs. 5QI 9 Isolation Under Congestion | **18.5x UL / 10.2x DL capacity, 19.4x lower latency under load** | `benchmark_qos.sh` |
| **Multi-gNodeB Mobility** | N2 `UEContextRelease` (`CM-IDLE`) & `Service Request` Switchover | `gNB1 (10.5.0.100)` $\rightarrow$ `gNB2 (10.5.0.101)`, **0% IP drop**, RTT `1.306 ms` | `verify_mobility.sh` |
| **5G-AKA Cryptography** | Milenage ($f_1..f_5$) & TS 33.501 KDFs ($K_{\text{AUSF}}, K_{\text{SEAF}}, K_{\text{AMF}}, K_{\text{gNB}}$) | **8/8 Bit-Exact Cryptographic Matches** (128-bit & 256-bit keys) | `audit_security.sh` |
| **NAS Integrity & Access**| `128-5G-IA2` (AES-128-CMAC) & Rogue SUCI Rejection | DL MAC `0x9e8ddfbd` & UL MAC `0xc21ea176` verified; Rogue SUCI `HTTP 404` | `audit_security.sh` |

---

## 4. Reference Packet Capture (`.pcap`) Artifact Inventory

All packet captures are stored under `captures/` and can be inspected visually in Wireshark on macOS or via `./scripts/analyze_signaling.sh`:

| Artifact File | Size | Frames | Captured 3GPP Procedures & Highlights |
|---|---|---|---|
| [5g_sa_registration.pcap](../captures/5g_sa_registration.pcap) | `505 KB` | `2,667` | Cold NG Setup, Initial Registration (SUCI), 5G-AKA Challenge/Response, SBI HTTP/2 vectors, NAS Security Mode, PDU Session Setup, N3 GTP-U ICMP |
| [5g_sa_qos_differentiation.pcap](../captures/5g_sa_qos_differentiation.pcap) | `109 KB` | `710` | Simultaneous establishment of `internet` (`ngap.fiveQI == 9`, PFCP QER `100M/50M`) and `ims` (`ngap.fiveQI == 1`, PFCP QER `1G/1G`), dual GTP-U tunnels |
| [5g_sa_mobility_handover.pcap](../captures/5g_sa_mobility_handover.pcap) | `109 KB` | `686` | Dual gNodeB `NGSetup` (`10.5.0.100` & `10.5.0.101`), `UEContextRelease` (`CM-IDLE`), `Service Request` via `gNB2`, PFCP DL F-TEID switchover, N3 path migration |

---

## 5. Live Demonstration Playbook

### 5.1 One-Command Full Platform Verification
Execute the master orchestrator to run all 7 verification suites sequentially and display the final scorecard:

```bash
./scripts/run_all_verifications.sh
```

### 5.2 Interactive Terminal Demonstration Commands

1. **Inspect Running 5G Core & RAN Microservices**:
   ```bash
   docker compose --profile ueransim ps
   ```
2. **Inspect Live UE 5GMM Status, 5G-GUTI, Multi-Cell Coverage, and Dual PDU Sessions**:
   ```bash
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status"
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "coverage"
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list"
   ```
3. **Run Live 5QI 9 vs. 5QI 1 Throughput, Jitter, and Latency-Under-Load Benchmark**:
   ```bash
   ./scripts/benchmark_qos.sh
   ```
4. **Run Live Multi-gNodeB Mobility & N3 GTP-U Tunnel Switchover (`gNB1` $\rightarrow$ `gNB2`)**:
   ```bash
   ./scripts/verify_mobility.sh
   ```
5. **Run Cryptographic 5G-AKA Key Hierarchy & `128-5G-IA2` AES-CMAC Audit**:
   ```bash
   ./scripts/audit_security.sh
   ```
6. **Open Captured Traces in Wireshark (macOS)**:
   ```bash
   open -a Wireshark captures/5g_sa_registration.pcap
   open -a Wireshark captures/5g_sa_qos_differentiation.pcap
   open -a Wireshark captures/5g_sa_mobility_handover.pcap
   ```
