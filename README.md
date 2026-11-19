# 5G Standalone (SA) Emulation Platform (Open5GS + UERANSIM)

An end-to-end cloud-native platform emulating a 3GPP Release 16/17 **5G Standalone (5G SA)** cellular telecommunications network, operating without physical radio hardware through containerized microservices and software-defined radio endpoints.

---

## 1. Overview and Architecture

The objective of this platform is to deploy, operate, and analyze an end-to-end 5G SA cellular network, providing complete observability over the 5G Service-Based Architecture (SBA), control plane signaling, and user plane packet forwarding.

### System Topology

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                              Docker Bridge Network (5g_sa_net - 10.5.0.0/16)           │
│                                                                                        │
│   ┌──────────────┐          N2 (NGAP / SCTP 38412)          ┌──────────────────────┐   │
│   │ ueransim-gnb │ ───────────────────────────────────────► │     open5gs-amf      │   │
│   │ (10.5.0.100) │                                          │     (10.5.0.20)      │   │
│   └──────┬───────┘                                          └──────────┬───────────┘   │
│          ▲                                                             │               │
│          │ Radio                                                       │ HTTP/2 (SBI)  │
│          │ (Uu)                                                        ▼               │
│   ┌──────┴───────┐          N3 (GTP-U / UDP 2152)           ┌──────────────────────┐   │
│   │ ueransim-ue  │ ═══════════════════════════════════════► │     open5gs-upf      │   │
│   │ (10.5.0.110) │                                          │     (10.5.0.40)      │   │
│   └──────────────┘                                          └──────────┬───────────┘   │
│                                                                        │ N4 (PFCP)     │
│                     ┌──────────────────────────────────────────────────┴───────────┐   │
│                     │ Service-Based Architecture (SBA) Control Plane Network       │   │
│                     │  • NRF (10.5.0.10)  • SMF (10.5.0.30)  • AUSF (10.5.0.50)    │   │
│                     │  • UDM (10.5.0.60)  • UDR (10.5.0.70)  • PCF (10.5.0.80)     │   │
│                     │  • MongoDB (10.5.0.2) • WebUI (10.5.0.90:9999)              │   │
│                     └──────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Implementation Phases & Roadmap

* [x] **Phase 1 — 5G SA Architecture & Containerized Environment Setup**
  * Hardware verification: 16 GB RAM validated (minimum 8 GB required for multi-NF stack).
  * Container engine validated (Docker v28.3+ & Docker Compose v2.39+).
  * Modular Docker Compose stack initialized with dedicated subnet `10.5.0.0/16`.
  * Architecture specifications and formal decisions documented ([ADR-001](docs/adr/0001-5g-sa-core-architecture-docker-containerization.md)).
* [x] **Phase 2 — Open5GS Core Deployment & Subscriber Provisioning**
  * Core orchestration with `docker compose up -d`.
  * Open5GS WebUI access on port 9999 (`admin` / `1423`).
  * Subscriber provisioning in MongoDB (IMSI `999700000000001`, Milenage $K$, $OP_c$, S-NSSAI slice SST 1, DNN `internet`).
  * Automated subscriber provisioning CLI script (`scripts/provision_subscriber.sh`).
* [x] **Phase 3 — UERANSIM gNodeB, UE & First Registration (Attach)**
  * Emulated gNodeB (`ueransim-gnb`) connected over N2/SCTP (`38412`) to AMF.
  * Emulated UE (`ueransim-ue`) authenticated via 5G-AKA Milenage.
  * 5GMM state `MM-REGISTERED/NORMAL-SERVICE` validated.
  * PDU Session established with TUN virtual interface `uesimtun0` (`10.45.0.3/32`).
  * End-to-end user-plane data forwarding verified with ICMP ping to UPF gateway (`10.45.0.1`).
  * Automated verification test suite added: `scripts/verify_attach.sh`.
* [x] **Phase 4 — Signaling Capture & Protocol Analysis (NAS/NGAP/PFCP/GTP-U)**
  * Automated packet capture orchestrator implemented (`scripts/capture_traffic.sh`).
  * End-to-end 5G SA signaling trace captured: `captures/5g_sa_registration.pcap`.
  * Control-plane procedures dissected (NGAP setup, 5G-AKA authentication, Security Mode Control, PDU Session Establishment).
  * User-plane N3 GTP-U encapsulation and ICMP echo data forwarding analyzed.
  * Automated CLI protocol analyzer tool added (`scripts/analyze_signaling.sh`).
  * Comprehensive 3GPP protocol specification and sequence documentation ([Signaling Analysis](docs/signaling-analysis.md)).
* [x] **Phase 5 — QoS & 5QI Traffic Differentiation**
  * Dual-PDU-Session QoS configuration: `internet` (5QI 9 Best-Effort MBB, ARP Priority 8, AMBR 100M DL / 50M UL) on `uesimtun0` vs. `ims` (5QI 1 Conversational Voice / Real-Time, ARP Priority 1, AMBR 1G DL / 1G UL) on `uesimtun1`.
  * N4 PFCP QER bitrate enforcement and Linux Traffic Control (`tc` HTB + SFQ/TBF) priority scheduling.
  * Automated throughput, VoNR UDP jitter, and loaded latency benchmark suite (`scripts/benchmark_qos.sh`).
  * Multi-session QoS packet trace (`captures/5g_sa_qos_differentiation.pcap`) and architectural specification ([QoS Analysis](docs/qos-analysis.md)).
* [x] **Phase 6 — Mobility & Intra-AMF Handover (Multi-gNodeB)**
  * Secondary base station deployed (`ueransim-gnb2` at `10.5.0.101`, NCI `0x000000020`, TAC `1`) alongside primary gNodeB (`ueransim-gnb` at `10.5.0.100`, NCI `0x000000010`).
  * Dual-cell radio coverage (`-1 dBm`) and N2 `UEContextRelease` (`CM-CONNECTED` $\rightarrow$ `CM-IDLE`) verified.
  * Inter-gNodeB Cell Reselection and NAS `Service Request` N3 GTP-U tunnel switchover validated with 100% IP and 5G-GUTI continuity (`scripts/verify_mobility.sh`).
  * Mobility packet capture (`captures/5g_sa_mobility_handover.pcap`) and specification ([Mobility Analysis](docs/mobility-analysis.md)).
* [x] **Phase 7 — Security Audit (5G-AKA) & Cryptographic Verification**
  * Independent recomputation and bit-for-bit verification of 3GPP TS 35.206 Milenage (`AUTN`) and TS 33.501 KDF key hierarchy ($K \rightarrow CK, IK \rightarrow K_{\text{AUSF}} \rightarrow K_{\text{SEAF}} \rightarrow K_{\text{AMF}} \rightarrow K_{\text{NASint}}, K_{\text{NASenc}}, K_{\text{gNB}}$) against wire captures (`scripts/audit_security.sh`).
  * Verification of 32-bit `128-5G-IA2` (AES-128-CMAC) NAS integrity tags (`0x9e8ddfbd` DL / `0xc21ea176` UL) and anti-bidding-down replayed UE security capabilities.
  * Identity privacy audit (SUCI vs. IMSI & 5G-GUTI pseudonymity) and live rogue subscriber rejection over `Nausf_UEAuthentication` ([Security Audit](docs/security-audit.md)).
* [x] **Phase 8 — End-to-End Evaluation & Demonstration**
  * Master 7-stage end-to-end verification orchestrator implemented (`scripts/run_all_verifications.sh`).
  * Consolidated 3GPP Release 16/17 interface conformance matrix, KPI summary, and live demonstration playbook ([Evaluation Report](docs/evaluation-report.md)).

---

## 3. Technology Stack

* **Core Network**: Open5GS (3GPP Release 16/17 compliant C-implementation).
* **RAN & Terminal Emulation**: UERANSIM v3.2.6.
* **Orchestration**: Docker Engine & Docker Compose.
* **Database Backend**: MongoDB 6.0.
* **Signaling Dissectors**: Wireshark / `tshark` (NGAP, NAS-5GS, PFCP, GTPv2).
* **Network Performance Benchmarking**: `iperf3`, `iproute2`, `ping`.

---

## 4. Repository Structure

```
open5gs-5g-core-platform/
├── README.md                      # Platform documentation and milestone tracking
├── .gitignore                     # Git exclusion rules
├── docker-compose.yaml            # 5G SA Core and RAN orchestration manifest
├── config/
│   ├── open5gs/                   # Open5GS Network Function configuration files
│   │   ├── amf.yaml               # Access and Mobility Management Function
│   │   ├── smf.yaml               # Session Management Function
│   │   ├── upf.yaml               # User Plane Function
│   │   ├── nrf.yaml               # Network Repository Function
│   │   ├── ausf.yaml              # Authentication Server Function
│   │   ├── udm.yaml               # Unified Data Management
│   │   ├── udr.yaml               # Unified Data Repository
│   │   ├── pcf.yaml               # Policy Control Function
│   │   └── bsf.yaml               # Binding Support Function
│   └── ueransim/                  # UERANSIM radio emulation configuration files
│       ├── open5gs-gnb.yaml       # Primary gNodeB 1 (10.5.0.100, NCI 0x10)
│       ├── open5gs-gnb2.yaml      # Secondary gNodeB 2 (10.5.0.101, NCI 0x20)
│       └── open5gs-ue.yaml        # User Equipment (Dual-cell search & Dual-DNN)
├── docs/
│   ├── architecture.md            # Detailed 3GPP 5G SA architecture reference
│   ├── signaling-analysis.md      # Phase 4 signaling flow and Wireshark dissection
│   ├── qos-analysis.md            # Phase 5 3GPP QoS model and 5QI benchmark report
│   ├── mobility-analysis.md       # Phase 6 multi-gNodeB mobility & N2/N3 switchover
│   ├── security-audit.md          # Phase 7 5G-AKA cryptographic hierarchy & NAS audit
│   ├── evaluation-report.md       # Phase 8 consolidated evaluation & demo report
│   └── adr/                       # Architecture Decision Records
│       ├── README.md              # ADR index
│       └── 0001-5g-sa-core-architecture-docker-containerization.md
├── scripts/
│   ├── validate_environment.sh    # Pre-flight environment validator
│   ├── provision_subscriber.sh    # Subscriber provisioning CLI script (5QI 9 & 5QI 1)
│   ├── verify_attach.sh           # Phase 3 Attach and PDU session validator
│   ├── capture_traffic.sh         # Phase 4 automated traffic capture tool
│   ├── analyze_signaling.sh       # Phase 4 containerized protocol analyzer
│   ├── benchmark_qos.sh           # Phase 5 automated 5QI QoS benchmark suite
│   ├── verify_mobility.sh         # Phase 6 multi-gNodeB mobility & switchover suite
│   ├── audit_security.sh          # Phase 7 5G-AKA KDF & 128-5G-IA2 cryptographic auditor
│   └── run_all_verifications.sh   # Phase 8 master end-to-end evaluation orchestrator
└── captures/                      # Storage for Wireshark captures (PCAP artifacts)
    ├── .gitkeep
    ├── 5g_sa_registration.pcap        # Phase 4 reference registration & data trace
    ├── 5g_sa_qos_differentiation.pcap # Phase 5 dual-session 5QI 9 vs 5QI 1 trace
    └── 5g_sa_mobility_handover.pcap   # Phase 6 multi-gNodeB N2/N3 switchover trace
```

---

## 5. Phase 1 Validation Guide

To verify that all completion criteria for Phase 1 are satisfied on your machine, run the pre-flight validator:

```bash
chmod +x scripts/validate_environment.sh
./scripts/validate_environment.sh
```

### Pre-flight Validator Output
```text
5G SA Platform - Environment Verification
[1/5] Checking System Memory (RAM >= 8 GB)... PASS (16 GB available)
[2/5] Checking Docker CLI... PASS (v28.3.3)
[3/5] Checking Docker Compose Plugin... PASS (v2.39.2-desktop.1)
[4/5] Checking Docker Daemon Status... PASS (Daemon running and responsive)
[5/5] Executing Test Container (Alpine Linux)... PASS (Container engine operational, Arch: aarch64)
Environment verification completed successfully.
```

Validate the Docker Compose manifest syntax:

```bash
docker compose config --quiet
# Returns 0 when the schema and configuration pass with zero warnings
```

---

## 6. Phase 2 Deployment and Provisioning Guide

### Starting the 5G Core Network
Start all 10 core network functions and supporting databases in detached mode:

```bash
docker compose up -d
```

Verify that all core containers report status `Up`:

```bash
docker compose ps
```

### Accessing the Web Management Console
Open your browser and navigate to:
* **URL**: [http://localhost:9999](http://localhost:9999)
* **Default Username**: `admin`
* **Default Password**: `1423`

### Subscriber Provisioning
Subscribers can be provisioned either through the WebUI console or via the automated CLI script:

```bash
./scripts/provision_subscriber.sh
```

This registers the default test subscriber matching `config/ueransim/open5gs-ue.yaml`:
* **IMSI**: `999700000000001`
* **Permanent Key ($K$)**: `465B5CE8B199B49FAA5F0A2EE238A6BC`
* **Operator Code ($OP_c$)**: `E8ED289DEBA952E4283B54E88E6183CA`
* **AMF**: `8000`
* **Slice (S-NSSAI)**: SST `1`
* **DNN**: `internet`

---

## 7. Phase 3 Radio Attachment & Verification Guide

### Starting UERANSIM gNodeB and UE
Launch the emulated base station and user equipment using the `ueransim` profile:

```bash
docker compose --profile ueransim up -d
```

### Running the Phase 3 Automated Verification Suite
Execute the automated validator to verify all 4 attachment and forwarding criteria:

```bash
./scripts/verify_attach.sh
```

**Validator Output**:
```text
5G SA Phase 3 - Radio Attachment & PDU Session Verification
[1/4] Verifying gNodeB N2 (SCTP/NGAP) association with AMF... PASS (NGAP Setup Successful)
[2/4] Verifying UE 5G-AKA Authentication and 5GMM Registration... PASS (State: MM-REGISTERED/NORMAL-SERVICE)
[3/4] Verifying PDU Session Establishment & TUN interface... PASS (PDU Session Active, IP: 10.45.0.3)
[4/4] Testing User-Plane IP Traffic (ping -I uesimtun0 10.45.0.1)... PASS (0% packet loss, avg RTT: 1.614 ms)

All Phase 3 verification criteria passed successfully.
```

### Inspecting UE Status with `nr-cli`
Inspect the live 5G registration state from inside the terminal:

```bash
docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status"
docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list"
```

---

## 8. Phase 4 Signaling Capture & Protocol Analysis Guide

### Capturing 5G SA Traffic
To trigger a clean gNodeB transport setup, UE registration, PDU session establishment, and user-plane ICMP data traffic while recording a unified `.pcap` capture on the Docker network bridge, run:

```bash
./scripts/capture_traffic.sh [optional_output_name.pcap]
```

By default, this writes the packet capture to `captures/5g_sa_registration.pcap`.

### Automated CLI Protocol Dissection
Analyze the packet capture file directly from the terminal without local Wireshark dependencies:

```bash
./scripts/analyze_signaling.sh [captures/5g_sa_registration.pcap]
```

This tool runs a containerized Wireshark/`tshark` engine (`nicolaka/netshoot`) to:
1. Print the complete protocol hierarchy (Ethernet -> IP -> SCTP/NGAP, UDP/PFCP, UDP/GTP-U/ICMP, TCP/HTTP2).
2. Format control-plane sequences across N2 (NGAP) and N1 (NAS-5GS).
3. Extract N4 (PFCP) session management transactions between SMF and UPF.
4. Dissect N3 (GTP-U) user-plane tunnels, displaying outer endpoints, TEIDs, inner IP flows, and ICMP payloads.
5. Execute an automated 10-point 3GPP conformance checklist.

### Visual Inspection with Wireshark (macOS)
To inspect the packet trace visually on macOS:

```bash
open -a Wireshark captures/5g_sa_registration.pcap
```

#### Essential Wireshark Display Filters:
* **All Control Plane (NGAP)**: `ngap`
* **NAS Mobility Management (5GMM)**: `nas-5gs.mm`
* **NAS Session Management (5GSM)**: `nas-5gs.sm`
* **N4 Session Control (PFCP)**: `pfcp`
* **N3 User-Plane Tunnel (GTP-U)**: `gtp`
* **Decapsulated User Data**: `icmp || ip.addr == 10.45.0.5`
* **Service-Based Architecture (SBI)**: `http2`
* **Unified Control Flow**: `ngap || pfcp || sctp.port == 38412 || udp.port == 8805`

For a deep-dive analysis of all information elements, cryptographic keys, and sequence diagrams, refer to [Signaling Analysis Documentation](docs/signaling-analysis.md).

---

## 9. Phase 5 QoS & 5QI Traffic Differentiation Guide

The platform provisions two concurrent, QoS-differentiated PDU sessions under Network Slice `SST: 1`:
* **PDU Session 1 (`internet` / `uesimtun0`)**: **5QI 9** (Non-GBR Best-Effort MBB, ARP Priority 8, Session-AMBR: `100 Mbps DL / 50 Mbps UL`).
* **PDU Session 2 (`ims` / `uesimtun1`)**: **5QI 1** (Real-Time Conversational Voice / Mission-Critical, ARP Priority 1, Pre-emption Capability Enabled, Session-AMBR: `1 Gbps DL / 1 Gbps UL`).

### Running the Automated QoS Benchmark Suite
Execute the end-to-end QoS benchmark script to verify control-plane 5QI profiles, apply kernel HTB/SFQ priority schedulers, and benchmark TCP throughput, VoNR UDP jitter, and latency under saturation:

```bash
./scripts/benchmark_qos.sh
```

**Benchmark Output**:
```text
SESSION / DNN      3GPP 5QI     UE TUN / IP        UL BITRATE     DL BITRATE     UDP JITTER   LOADED RTT    
-----------------  -----------  -----------------  -------------  -------------  -----------  ------------- 
internet (MBB)     5QI 9 (P8)   uesimtun0 (10.45.0.7) 47.49 Mbps     92.08 Mbps     0.230 ms     16.391 ms     
ims (Real-Time)    5QI 1 (P1)   uesimtun1 (10.45.1.7) 860.18 Mbps    938.50 Mbps    0.137 ms     1.222 ms      

All Phase 5 QoS & 5QI traffic differentiation benchmarks passed successfully.
```

### Inspecting the Multi-Session QoS Packet Capture
Open `captures/5g_sa_qos_differentiation.pcap` in Wireshark or run the CLI analyzer:

```bash
./scripts/analyze_signaling.sh captures/5g_sa_qos_differentiation.pcap
open -a Wireshark captures/5g_sa_qos_differentiation.pcap
```

For full architectural diagrams, wire-level NGAP/PFCP QER dissections, and performance analysis, refer to [QoS Analysis Documentation](docs/qos-analysis.md).

---

## 10. Phase 6 Multi-gNodeB Mobility & N2/N3 Switchover Guide

The platform deploys two distinct 5G NR base stations connected to the same AMF (`10.5.0.20:38412`) and UPF (`10.5.0.40:2152`):
* **Primary Base Station (`ueransim-gnb`)**: IP `10.5.0.100`, NR Cell Identity `0x000000010`, TAC `1`.
* **Secondary Base Station (`ueransim-gnb2`)**: IP `10.5.0.101`, NR Cell Identity `0x000000020`, TAC `1`.

### Running the Automated Mobility Verification Suite
Execute the mobility verification script (optionally passing `--capture` to record the packet trace):

```bash
./scripts/verify_mobility.sh [--capture 5g_sa_mobility_handover.pcap]
```

**Verification Output**:
```text
5G SA Phase 6 - Multi-gNodeB Mobility & N2/N3 Path Switchover Verification

[1/6] Attaching UE to Primary gNodeB 1 (10.5.0.100, NCI 0x10)... PASS (GUTI TMSI: 0xc000007a, IPs: 10.45.0.12, 10.45.1.12)
[2/6] Activating Secondary gNodeB 2 (10.5.0.101, NCI 0x20) & verifying coverage... PASS (Both NCI 0x10 and NCI 0x20 detected at -1 dBm)
[3/6] Executing N2 UEContextRelease on gNodeB 1 (CM-CONNECTED -> CM-IDLE)... PASS (State: CM-IDLE, PDU sessions preserved)
[4/6] Performing Cell Reselection & N3 Tunnel Switchover to gNodeB 2 (10.5.0.101)... PASS (Connected to gNB2 [10.5.0.101], AMF-UE-NGAP-ID: 13)
[5/6] Verifying IP Continuity & User-Plane GTP-U Forwarding via gNodeB 2... PASS (IPs unchanged: 10.45.0.12, 10.45.1.12 | 0% loss, RTT: 1.162 ms)
[6/6] Restoring Primary gNodeB 1 for full dual-cell operation... PASS (gNB1 [10.5.0.100] & gNB2 [10.5.0.101] both active)

All Phase 6 multi-gNodeB mobility and N2/N3 path switchover checks passed successfully.
```

For full sequence diagrams, RM/CM state transition specifications, and frame-level dissections, refer to [Mobility Analysis Documentation](docs/mobility-analysis.md).

---

## 11. Phase 7 5G-AKA Cryptographic & NAS Security Audit Guide

Execute the automated cryptographic auditor to recompute the 3GPP TS 35.206 Milenage vectors, the TS 33.501 KDF key hierarchy ($K_{\text{AUSF}}, XRES^*, HXRES^*, K_{\text{SEAF}}, K_{\text{AMF}}, K_{\text{NASint}}, K_{\text{NASenc}}, K_{\text{gNB}}$), and the `128-5G-IA2` (AES-128-CMAC) NAS integrity tags against the captured packet trace:

```bash
./scripts/audit_security.sh [captures/5g_sa_registration.pcap]
```

**Security Audit Output**:
```text
5G SA Phase 7 - 5G-AKA Cryptographic Hierarchy & NAS Security Audit

[1/5] Extracting captured 5G-AKA vectors, NAS MACs, and KgNB from pcap... OK

[2/5] Auditing Milenage (TS 35.206) & 3GPP TS 33.501 Key Hierarchy...
  -> Milenage AUTN (TS 35.206)            [MATCH]
  -> 5G-AKA XRES* / RES* (TS 33.501 A.4)  [MATCH]
  -> 5G-AKA HXRES* (TS 33.501 A.5)        [MATCH]
  -> 256-bit K_AUSF (TS 33.501 A.2)       [MATCH]
  -> 256-bit K_SEAF (TS 33.501 A.6)       [MATCH]
  -> 256-bit K_gNB  (TS 33.501 A.9)       [MATCH]
  -> NAS-MAC DL SMC (128-5G-IA2 CMAC)     [MATCH]
  -> NAS-MAC UL SMP (128-5G-IA2 CMAC)     [MATCH]

[3/5] Auditing Identity Privacy (SUCI in Initial Reg & 5G-S-TMSI in Service Req)... PASS (Mobile Identity Type=1 [SUCI], Active 5G-TMSI=0xc000007a)
[4/5] Auditing Anti-Bidding-Down Protection (Replayed UE Security Capabilities)... PASS (Replayed UE Security Capabilities verified inside integrity-protected SMC)
[5/5] Testing Rogue Subscriber Rejection via Nausf_UEAuthentication SBI... PASS (Rogue SUCI rejected by AUSF/UDM with HTTP 404)

All Phase 7 5G-AKA cryptographic hierarchy and NAS security audit checks passed successfully.
```

For mathematical KDF specifications and the full 256-bit key hierarchy audit table, refer to [Security Audit Documentation](docs/security-audit.md).

---

## 12. Phase 8 End-to-End Evaluation & Live Demonstration Guide

To run the complete 7-stage automated platform evaluation across all architectural, signaling, QoS, mobility, and cryptographic requirements with a single command:

```bash
./scripts/run_all_verifications.sh
```

**Consolidated Scorecard Output**:
```text
Consolidated 5G Standalone Platform Evaluation Scorecard
EVALUATION STAGE                                                     STATUS    
-------------------------------------------------------------------- --------  
Stage 1: Environment & Container Engine Validation (Phase 1)         PASS      
Stage 2: 5G Core Deployment & Dual-5QI Subscriber Provisioning (Phase 2) PASS      
Stage 3: Multi-gNodeB Mobility & N2/N3 Tunnel Switchover (Phase 6)   PASS      
Stage 4: Radio Attachment & User-Plane Connectivity Verification (Phase 3) PASS      
Stage 5: 3GPP Control & User-Plane Protocol Dissection (Phase 4)     PASS      
Stage 6: QoS & 5QI Traffic Differentiation Benchmark (Phase 5)       PASS      
Stage 7: 5G-AKA Cryptographic Hierarchy & NAS Security Audit (Phase 7) PASS      

All 7/7 end-to-end 5G Standalone verification stages passed in 59s.
```

For the full 3GPP Release 16/17 interface conformance matrix, consolidated experimental KPI table, and interactive live demonstration playbook, refer to [End-to-End Evaluation Report](docs/evaluation-report.md).

---

## 13. Git Workflow and Branching Strategy

To maintain complete reproducibility, traceability, and high software engineering standards, the repository follows a disciplined Git Flow:

* **Trunk Branch (`main`)**: Protected, always in a verified and deployable state. Each phase milestone lands here via Pull Request once all verification criteria are satisfied.
* **Feature Branches (`feature/phase-<N>-<topic>`)**: Dedicated branch per engineering phase. All work is partitioned into granular, atomic steps.
* **Commit Conventions**: Strict adherence to Conventional Commits:
  * `feat(<scope>)`: New capability, container service, or configuration.
  * `fix(<scope>)`: Bug resolution or configuration correction.
  * `docs(<scope>)`: Architectural records, README updates, technical guides.
  * `test(<scope>)`: Verification scripts, traffic generation, assertions.
  * `refactor(<scope>)`: Structural reorganization without changing behavior.
* **Pull Request Lifecycle**: Feature branches are reviewed, validated with automated pre-flight checks, and squashed/merged into `main` with detailed release summaries.

---

## 14. Technical References & Specifications

* **Open5GS Official Documentation**: [open5gs.org/open5gs/docs](https://open5gs.org/open5gs/docs/)
* **Nick vs Networking — 5G Core with Open5GS & UERANSIM**: [nickvsnetworking.com/my-first-5g-core-open5gs-and-ueransim](https://nickvsnetworking.com/my-first-5g-core-open5gs-and-ueransim/)
* **Rahasak — 5G Core Network Setup with Open5GS and UERANSIM**: [medium.com/rahasak/5g-core-network-setup-with-open5gs-and-ueransim-cd0e77025fd7](https://medium.com/rahasak/5g-core-network-setup-with-open5gs-and-ueransim-cd0e77025fd7)
* **3GPP Standards**:
  * TS 23.501: System architecture for the 5G System (5GS).
  * TS 38.413: NG-RAN NG Application Protocol (NGAP).
  * TS 24.501: Non-Access-Stratum (NAS) protocol for 5GS.
  * TS 33.501: Security architecture and procedures for 5GS (5G-AKA).
  * TS 29.244: Interface between the Control Plane and the User Plane nodes (PFCP).
