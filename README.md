# 5G Standalone (SA) Emulation Platform (Open5GS + UERANSIM)

Repository for Practical Work 2 (TP2) of the **Mobile Communications Networks and Services** course (*Redes e Serviços de Comunicações Móveis - RSCM*), Master in Informatics Engineering (MEI) / Degree in Informatics Engineering (LEI), **University of Trás-os-Montes e Alto Douro (UTAD)**, Academic Year 2026/2027.

---

## 1. Overview and Architecture

The objective of this platform is to deploy, operate, and analyze an end-to-end **5G Standalone (5G SA)** cellular network adhering to 3GPP Release 16/17 standards, completely hardware-free, leveraging containerized microservices.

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

## 2. Weekly Implementation Milestones (TP2)

* [x] **Week 8 — 5G SA Architecture & Docker Environment Setup**
  * Hardware requirements confirmed: 16 GB RAM available (min. 8 GB required by protocol).
  * Docker Engine (v28.3+) and Docker Compose (v2.39+) validated via pre-flight script.
  * Modular Docker Compose stack created with dedicated subnet `10.5.0.0/16`.
  * Architecture specifications and Decision Records formalised ([ADR-001](docs/adr/0001-5g-sa-core-architecture-docker-containerization.md)).
* [ ] **Week 9 — Open5GS Core Deployment & Subscriber Provisioning**
  * Core orchestration with `docker compose up -d`.
  * Open5GS WebUI access on port 9999.
  * Subscriber provisioning in MongoDB (IMSI, Milenage $K_i$, $OP_c$, S-NSSAI slice).
* [ ] **Week 10 — UERANSIM gNodeB, UE & First Registration**
  * Integration of emulated gNodeB (`ueransim-gnb`) connecting over N2/SCTP.
  * Integration of emulated UE (`ueransim-ue`) initiating 5G-AKA authentication.
  * Attach procedure validation (`Registration Accept` in core logs).
* [ ] **Week 11 — Signaling Capture & Analysis (NAS/NGAP)**
  * Wireshark / `tshark` capture on bridge interface `5g_sa_net`.
  * Isolation of `Registration Request`, `Authentication Request/Response`, `Security Mode Command/Complete`, and `PDU Session Establishment`.
  * **Milestone Deliverable**: Annotated PCAP capture.
* [ ] **Week 12 — QoS & 5QI Traffic Differentiation**
  * Multi-flow simulation (Voice 5QI 1 vs. Video 5QI 4 / Best-Effort 5QI 9).
  * Throughput, latency, and jitter benchmark using `iperf3` and `ping`.
* [ ] **Week 13 — Mobility & Intra-AMF Handover**
  * Configuration of secondary gNodeB (`ueransim-gnb2`).
  * Execution of intra-AMF Xn/N2 handover without session drop.
* [ ] **Week 14 — Security Audit & Troubleshooting Consolidation**
  * Deep-dive audit of 5G-AKA keys ($K_{AUSF}$, $K_{SEAF}$, $K_{AMF}$) and NAS ciphering/integrity.
  * Preparation for final defense checklist.
* [ ] **Week 15 — Final Reports & Live Demonstration**
  * Final submission of TP1 and TP2 reports.
  * 10-minute presentation and live end-to-end demonstration.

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
│   │   └── pcf.yaml               # Policy Control Function
│   └── ueransim/                  # UERANSIM radio emulation configuration files
│       ├── open5gs-gnb.yaml       # gNodeB (Base Station) configuration
│       └── open5gs-ue.yaml        # User Equipment (Mobile Terminal) configuration
├── docs/
│   ├── architecture.md            # Detailed 3GPP 5G SA architecture reference
│   └── adr/                       # Architecture Decision Records
│       ├── README.md              # ADR index
│       └── 0001-5g-sa-core-architecture-docker-containerization.md
├── scripts/
│   └── validate_environment.sh    # Pre-flight environment validator
└── captures/                      # Storage for Wireshark captures (Week 11 PCAP)
    └── .gitkeep
```

---

## 5. Week 8 Validation Guide

To verify that all completion criteria for Week 8 are satisfied on your machine, run the pre-flight validator:

```bash
chmod +x scripts/validate_environment.sh
./scripts/validate_environment.sh
```

### Pre-flight Validator Output
```text
=====================================================
  RSCM TP2 - 5G SA Environment Pre-Flight Validator 
=====================================================
[1/5] Checking System Memory (RAM >= 8 GB)... PASS (16 GB available)
[2/5] Checking Docker CLI... PASS (v28.3.3)
[3/5] Checking Docker Compose Plugin... PASS (v2.39.2-desktop.1)
[4/5] Checking Docker Daemon Status... PASS (Daemon running and responsive)
[5/5] Executing Test Container (Alpine Linux)... PASS (Container engine operational, Arch: aarch64)
-----------------------------------------------------
>>> ALL WEEK 8 COMPLETION CRITERIA ARE MET! <<<
```

Validate the Docker Compose manifest syntax:

```bash
docker compose config --quiet
```
*(Returns `0` when the schema and configuration pass with zero warnings).*
