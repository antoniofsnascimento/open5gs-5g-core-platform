# 5G Standalone (SA) Emulation Platform (Open5GS + UERANSIM)

This repository contains a containerised emulation of a 3GPP Release 16/17 **5G Standalone (SA)** network. The Open5GS core network functions and the UERANSIM gNodeBs and user equipment (UE) run as containers on a single Docker bridge network, so the complete system can be deployed on one workstation without radio hardware. The platform is used to study registration and PDU session establishment, NAS/NGAP signalling, QoS differentiation by 5QI, mobility between gNodeBs and the 5G-AKA security procedures, with packet captures and measurement records as experimental evidence.

---

## 1. Architecture

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                              Docker Bridge Network (5g_sa_net - 10.5.0.0/16)           │
│                                                                                        │
│   ┌──────────────┐          N2 (NGAP / SCTP 38412)          ┌──────────────────────┐   │
│   │ ueransim-gnb │ ───────────────────────────────────────► │     open5gs-amf      │   │
│   │ (10.5.0.100) │                                          │     (10.5.0.20)      │   │
│   │ ueransim-gnb2│                                          └──────────┬───────────┘   │
│   │ (10.5.0.101) │                                                     │ HTTP/2 (SBI)  │
│   └──────┬───────┘                                                     ▼               │
│          ▲ Radio (Uu, simulated over UDP)                                              │
│   ┌──────┴───────┐          N3 (GTP-U / UDP 2152)           ┌──────────────────────┐   │
│   │ ueransim-ue  │ ═══════════════════════════════════════► │     open5gs-upf      │   │
│   │ (10.5.0.110) │                                          │     (10.5.0.40)      │   │
│   └──────────────┘                                          └──────────┬───────────┘   │
│                                                                        │ N4 (PFCP)     │
│                     ┌──────────────────────────────────────────────────┴───────────┐   │
│                     │ Service-Based Architecture (SBA) Control Plane               │   │
│                     │  • NRF (10.5.0.10)  • SMF (10.5.0.30)  • AUSF (10.5.0.50)    │   │
│                     │  • UDM (10.5.0.60)  • UDR (10.5.0.70)  • PCF (10.5.0.80)     │   │
│                     │  • BSF (10.5.0.85)  • MongoDB (10.5.0.2)                     │   │
│                     │  • WebUI (10.5.0.90:9999)                                    │   │
│                     └──────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

The N3 arrow is logical: GTP-U is carried between the gNodeB and the UPF, while the UE delivers its IP packets to the gNodeB over the simulated radio link. The network functions, interfaces and addressing plan are specified in [docs/architecture.md](docs/architecture.md); the design decisions are recorded in [docs/adr/](docs/adr/README.md).

| Component | Version | Role |
|---|---|---|
| Open5GS (`gradiant/open5gs:2.7.0`) | 2.7.0 | 5G Core: NRF, UDR, UDM, AUSF, PCF, BSF, AMF, SMF, UPF |
| UERANSIM (`gradiant/ueransim:3.2.6`) | 3.2.6 | Two gNodeBs and one UE |
| MongoDB | 6.0 | Subscriber database |
| Open5GS WebUI | 2.7.0 | Subscriber management |
| Wireshark / `tshark` | 4.6 | Protocol dissection (NGAP, NAS-5GS, PFCP, GTP-U, HTTP/2) |
| `iperf3`, `ping`, Linux `tc` | 3.9 / iputils / iproute2 | Throughput, latency, jitter and queue emulation |

---

## 2. Scope

The platform covers five functional areas. Each area is supported by a configuration, an automated procedure and a technical document.

| Area | Content | Procedure | Document |
|---|---|---|---|
| Deployment and registration | Core deployment, subscriber provisioning, gNodeB association, initial registration with 5G-AKA, two PDU sessions | `validate_environment.sh`, `provision_subscriber.sh`, `verify_attach.sh` | [architecture.md](docs/architecture.md) |
| Signalling analysis | Capture of registration and PDU session establishment; dissection of NGAP, NAS-5GS, PFCP, GTP-U and SBI; annotated capture | `capture_traffic.sh`, `annotate_capture.sh`, `analyze_signaling.sh` | [signaling-analysis.md](docs/signaling-analysis.md) |
| Quality of Service | Two sessions with 5QI 9 and 5QI 7; Session-AMBR enforcement; latency and jitter at a shared bottleneck | `benchmark_qos.sh`, `summarize_qos.py` | [qos-analysis.md](docs/qos-analysis.md) |
| Mobility | Two gNodeBs; idle-mode mobility with UE Context Release and Service Request | `verify_mobility.sh` | [mobility-analysis.md](docs/mobility-analysis.md) |
| Security | 5G-AKA key hierarchy, NAS security context, identity privacy, transport protection | `audit_security.sh` | [security-audit.md](docs/security-audit.md) |

The consolidated results are presented in [docs/evaluation-report.md](docs/evaluation-report.md), and operational problems with their resolution in [docs/troubleshooting.md](docs/troubleshooting.md).

---

## 3. Repository Structure

```
open5gs-5g-core-platform/
├── README.md
├── docker-compose.yaml            # Orchestration of the core, RAN and UE containers
├── config/
│   ├── open5gs/                   # NF configuration (amf, smf, upf, nrf, ausf, udm, udr, pcf, bsf)
│   └── ueransim/
│       ├── open5gs-gnb.yaml       # gNodeB 1 (10.5.0.100, NCI 0x000000010)
│       ├── open5gs-gnb2.yaml      # gNodeB 2 (10.5.0.101, NCI 0x000000020)
│       └── open5gs-ue.yaml        # UE (two gNodeBs in the search list, two DNNs)
├── docs/
│   ├── architecture.md            # Architecture and technical specification
│   ├── signaling-analysis.md      # Registration and PDU session signalling
│   ├── qos-analysis.md            # QoS model, method and results
│   ├── mobility-analysis.md       # Mobility between gNodeBs
│   ├── security-audit.md          # 5G-AKA and security assessment
│   ├── evaluation-report.md       # Consolidated evaluation
│   ├── troubleshooting.md         # Operational problems and resolution
│   └── adr/                       # Architecture Decision Records
├── scripts/                       # Deployment, capture, analysis and measurement procedures
├── results/qos/<UTC timestamp>/   # Raw iperf3, ping and tc records and summary of each QoS run
└── captures/
    ├── 5g_sa_registration.pcap             # Registration and PDU session establishment
    ├── 5g_sa_registration_annotated.pcapng # Same trace with frame comments
    ├── 5g_sa_qos_differentiation.pcap      # Two sessions with 5QI 9 and 5QI 7
    └── 5g_sa_idle_mobility.pcap            # Idle-mode mobility from gNodeB 1 to gNodeB 2
```

---

## 4. Requirements and Deployment

### 4.1 Requirements

A host with at least 8 GB of RAM, Docker Engine and the Docker Compose plugin. The reference environment was macOS on Apple Silicon (16 GB RAM, Docker 28.3.3, Docker Compose 2.39.2, LinuxKit kernel 6.10.14). Wireshark is optional, since the analysis scripts run `tshark` inside the `nicolaka/netshoot` container.

```bash
chmod +x scripts/*.sh
./scripts/validate_environment.sh
docker compose config --quiet
```

### 4.2 Core Network and Subscriber

```bash
docker compose up -d
./scripts/provision_subscriber.sh
```

The WebUI is available at [http://localhost:9999](http://localhost:9999) (default account `admin` / `1423`). The WebUI and MongoDB are published on the loopback interface only, because MongoDB runs without authentication and the WebUI uses the default development account. Subscribers may be created either in the WebUI or with the provisioning script; both write the same document to MongoDB.

| Parameter | Value |
|---|---|
| IMSI | `999700000000001` |
| K / OPc | `465B5CE8B199B49FAA5F0A2EE238A6BC` / `E8ED289DEBA952E4283B54E88E6183CA` |
| AMF field | `8000` |
| S-NSSAI | SST 1 |
| Session `internet` | 5QI 9, ARP 8, Session-AMBR 50 Mbit/s UL / 100 Mbit/s DL |
| Session `ims` | 5QI 7, ARP 1, Session-AMBR 1 Gbit/s UL / 1 Gbit/s DL |

### 4.3 Radio Access Network and UE

```bash
docker compose --profile ueransim up -d
./scripts/verify_attach.sh
```

Reference output:
```text
5G SA Phase 3 - Radio Attachment & PDU Session Verification
[1/4] Verifying gNodeB N2 (SCTP/NGAP) association with AMF... PASS (NGAP Setup Successful)
[2/4] Verifying UE 5G-AKA Authentication and 5GMM Registration... PASS (State: MM-REGISTERED/NORMAL-SERVICE)
[3/4] Verifying PDU Session Establishment & TUN interface... PASS (PDU Session Active, IP: 10.45.0.7,10.45.1.7)
[4/4] Testing User-Plane IP Traffic (ping -I uesimtun0 10.45.0.1)... PASS (0% packet loss, avg RTT: 1.345 ms)

All Phase 3 verification criteria passed successfully.
```

The UE state can be inspected with `docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status"` and `--exec "ps-list"`.

---

## 5. Experimental Procedures

### 5.1 Signalling Capture and Analysis

```bash
./scripts/capture_traffic.sh [output_name.pcap]   # records the bridge during a full registration
./scripts/annotate_capture.sh                     # writes the annotated pcapng
./scripts/analyze_signaling.sh [capture.pcap]     # tshark summary and procedure checklist
```

The capture procedure stops the UE and gNodeB 2, restarts gNodeB 1 (NG Setup), starts the UE (registration and two PDU sessions) and generates ICMP traffic on both sessions. The analysis script checks the presence of 13 procedures, including Registration Accept and PDU Session Establishment Accept.

The AMF negotiates the null ciphering algorithm (5G-EA0), but NAS messages after the Security Mode Command carry a "ciphered" security header. Wireshark therefore shows them as encrypted unless the NAS-5GS preference **"Try to detect and decode 5G-EA0 ciphered messages"** (`nas-5gs.null_decipher`) is enabled.

| Purpose | Display filter |
|---|---|
| Annotated frames | `frame.comment` |
| Registration Request / Accept / Complete | `nas_5gs.mm.message_type in {0x41, 0x42, 0x43}` |
| PDU Session Establishment Request / Accept | `nas_5gs.sm.message_type in {0xc1, 0xc2}` |
| N2, N4, N3, SBI | `ngap`, `pfcp`, `gtp`, `http2` |

### 5.2 Quality of Service

```bash
./scripts/benchmark_qos.sh
```

The procedure performs two experiments, three repetitions each, and stores the raw records in `results/qos/<UTC timestamp>/`. Experiment A measures TCP throughput per session without traffic control, in order to determine whether the Session-AMBR is enforced. Experiment B creates a 20 Mbit/s downlink bottleneck on the UPF and compares a FIFO queue with priority scheduling of the 5QI 7 session, using ICMP round-trip time and the jitter of a 64 kbit/s voice-like UDP stream.

### 5.3 Mobility

```bash
./scripts/verify_mobility.sh [--capture 5g_sa_idle_mobility.pcap]
```

UERANSIM 3.2.6 does not implement handover procedures. The procedure therefore evaluates idle-mode mobility: the UE is released to CM-IDLE on gNodeB 1, gNodeB 1 is removed, and the UE resumes service through gNodeB 2 with a NAS Service Request, after which the SMF moves the N3 downlink tunnel to gNodeB 2.

### 5.4 Security

```bash
./scripts/audit_security.sh [captures/5g_sa_registration.pcap]
```

The procedure recomputes the Milenage functions and the TS 33.501 key derivation chain from the parameters present in the captured SBI exchange, verifies the 128-5G-IA2 message authentication codes, compares the UE security capabilities sent and replayed, tests the rejection of an unknown subscriber, and reports the security properties of the deployment.

### 5.5 Complete Verification

```bash
./scripts/run_all_verifications.sh
```

Reference execution (2026-11-19):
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

All 7/7 end-to-end 5G Standalone verification stages passed in 205s.
```

---

## 6. Summary of Results

| Area | Result | Evidence |
|---|---|---|
| Registration | Initial registration with 5G-AKA, Security Mode (128-5G-IA2, 5G-EA0) and two PDU sessions; user-plane RTT of about 1–2 ms | `5g_sa_registration.pcap`, `verify_attach.sh` |
| Session-AMBR | Session `internet` limited to 56.77 ± 0.37 Mbit/s UL and 113.85 ± 0.79 Mbit/s DL for an AMBR of 50/100 Mbit/s | `results/qos/20261119T165329Z/` |
| Scheduling at a bottleneck | 5QI 7 session: RTT 58.34 ± 14.72 ms and jitter 10.08 ± 1.02 ms with FIFO; 1.39 ± 0.07 ms and 0.32 ± 0.02 ms with priority scheduling | `results/qos/20261119T165329Z/` |
| Mobility | Service Request through gNodeB 2, N3 downlink tunnel moved to `10.5.0.101`, UE addresses preserved | `5g_sa_idle_mobility.pcap` |
| Security | 8/8 recomputed values equal to the captured ones; capabilities replayed without modification; unknown SUCI rejected (HTTP 404); null-scheme SUCI, null NAS ciphering and SBI without TLS identified | `audit_security.sh`, [security-audit.md](docs/security-audit.md) |

---

## 7. Limitations

* **Handover.** UERANSIM 3.2.6 implements no Xn or N2 handover procedure, so connected-mode mobility cannot be evaluated with this toolchain.
* **5QI-based scheduling.** Neither UERANSIM nor the Open5GS UPF schedules packets according to the 5QI. The scheduling effect is reproduced with Linux `tc` on the UPF downlink and is reported as an emulation.
* **Dedicated QoS flows.** UERANSIM does not process network-initiated PDU Session Modification, so QoS differentiation is obtained with two PDU sessions, each with its default QoS flow.
* **Radio link.** The UE–gNodeB link is simulated over UDP, without radio measurements; throughput close to 1 Gbit/s saturates it and causes a radio link failure in the UE.
* **N6.** User-plane traffic terminates at the UPF (`10.45.0.1`); no external data network is attached.
* **Laboratory security configuration.** The SUCI uses the null scheme, NAS uses null ciphering and the SBI uses HTTP/2 without TLS, as described in [security-audit.md](docs/security-audit.md).

---

## 8. Development Workflow

Each work package was developed on a dedicated branch (`feature/phase-<N>-<topic>`) and integrated into `main` through a non-fast-forward merge. Commit messages follow the Conventional Commits specification (`feat`, `fix`, `docs`, `test`, `refactor`, with a scope).

---

## 9. References

* Open5GS documentation: <https://open5gs.org/open5gs/docs/>
* UERANSIM documentation (wiki: Feature Set, Usage, Release Notes): <https://github.com/aligungr/UERANSIM/wiki>
* 3GPP TS 23.501 V17.9.0 (ETSI TS 123 501), *System architecture for the 5G System (5GS)*.
* 3GPP TS 23.502, *Procedures for the 5G System (5GS)*.
* 3GPP TS 24.501, *Non-Access-Stratum (NAS) protocol for 5G System (5GS)*.
* 3GPP TS 29.244, *Interface between the Control Plane and the User Plane nodes (PFCP)*.
* 3GPP TS 29.281, *GPRS Tunnelling Protocol User Plane (GTPv1-U)*.
* 3GPP TS 33.501 V17.7.0 (ETSI TS 133 501), *Security architecture and procedures for 5G system*.
* 3GPP TS 35.206, *Specification of the MILENAGE algorithm set*.
* 3GPP TS 38.413, *NG-RAN; NG Application Protocol (NGAP)*.
