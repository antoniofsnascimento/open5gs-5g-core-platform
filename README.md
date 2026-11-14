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
* [ ] **Phase 3 — UERANSIM gNodeB, UE & First Registration (Attach)**
  * Integration of emulated gNodeB (`ueransim-gnb`) connecting over N2/SCTP.
  * Integration of emulated UE (`ueransim-ue`) initiating 5G-AKA authentication.
  * Attach procedure validation (`Registration Accept` in core logs).
* [ ] **Phase 4 — Signaling Capture & Protocol Analysis (NAS/NGAP)**
  * Wireshark / `tshark` capture on bridge interface `5g_sa_net`.
  * Isolation of `Registration Request`, `Authentication Request/Response`, `Security Mode Command/Complete`, and `PDU Session Establishment`.
  * Annotated PCAP trace artifact.
* [ ] **Phase 5 — QoS & 5QI Traffic Differentiation**
  * Multi-flow simulation (Voice 5QI 1 vs. Video 5QI 4 / Best-Effort 5QI 9).
  * Throughput, latency, and jitter benchmark using `iperf3` and `ping`.
* [ ] **Phase 6 — Mobility & Intra-AMF Handover**
  * Configuration of secondary gNodeB (`ueransim-gnb2`).
  * Execution of intra-AMF Xn/N2 handover without session drop.
* [ ] **Phase 7 — Security Audit (5G-AKA) & Verification**
  * Deep-dive audit of 5G-AKA keys ($K_{AUSF}$, $K_{SEAF}$, $K_{AMF}$) and NAS ciphering/integrity.
* [ ] **Phase 8 — End-to-End Evaluation & Demonstration**
  * Final consolidated system validation and verification report.
  * Live end-to-end demonstration.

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
│   ├── validate_environment.sh    # Pre-flight environment validator
│   └── provision_subscriber.sh    # Subscriber provisioning CLI script
└── captures/                      # Storage for Wireshark captures (Phase 4 PCAP)
    └── .gitkeep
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

## 7. Git Workflow and Branching Strategy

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

## 8. Technical References & Specifications

* **Open5GS Official Documentation**: [open5gs.org/open5gs/docs](https://open5gs.org/open5gs/docs/)
* **Nick vs Networking — 5G Core with Open5GS & UERANSIM**: [nickvsnetworking.com/my-first-5g-core-open5gs-and-ueransim](https://nickvsnetworking.com/my-first-5g-core-open5gs-and-ueransim/)
* **Rahasak — 5G Core Network Setup with Open5GS and UERANSIM**: [medium.com/rahasak/5g-core-network-setup-with-open5gs-and-ueransim-cd0e77025fd7](https://medium.com/rahasak/5g-core-network-setup-with-open5gs-and-ueransim-cd0e77025fd7)
* **3GPP Standards**:
  * TS 23.501: System architecture for the 5G System (5GS).
  * TS 38.413: NG-RAN NG Application Protocol (NGAP).
  * TS 24.501: Non-Access-Stratum (NAS) protocol for 5GS.
  * TS 33.501: Security architecture and procedures for 5GS (5G-AKA).
  * TS 29.244: Interface between the Control Plane and the User Plane nodes (PFCP).
