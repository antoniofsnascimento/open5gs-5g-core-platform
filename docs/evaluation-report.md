# Consolidated Evaluation

---

## 1. Summary

The platform comprises **Open5GS 2.7.0** (nine network functions: NRF, UDR, UDM, AUSF, PCF, BSF, AMF, SMF and UPF), MongoDB and the Open5GS WebUI, and **UERANSIM 3.2.6** (two gNodeBs and one UE with two PDU sessions), in a total of 14 containers on the bridge network `5g_sa_net` (`10.5.0.0/16`).

The evaluation covers:
* initial registration with 5G-AKA, establishment of the NAS security context, establishment of two PDU sessions and N3 user-plane traffic;
* two sessions with different 5QIs (9 and 7), signalled in PFCP and NGAP, with measurement of Session-AMBR enforcement and of the effect of 5QI-aware scheduling at a bottleneck;
* idle-mode mobility between two gNodeBs, with transfer of the N3 downlink tunnel and preservation of the UE addresses;
* verification of the 5G-AKA key hierarchy and NAS message authentication codes, protection against bidding-down, rejection of an unknown subscriber, and assessment of the security configuration.

The following aspects are outside the capabilities of the toolchain and are not evaluated:
* **intra-AMF handover** (Xn or N2), not implemented in UERANSIM 3.2.6 ([ADR-003](adr/0003-idle-mode-mobility-instead-of-handover.md));
* **5QI-based scheduling by the network functions**, not performed by UERANSIM or the Open5GS UPF; its effect is reproduced with Linux `tc` ([ADR-004](adr/0004-qos-measurement-methodology.md));
* **N6 towards an external data network**: user-plane traffic terminates at the UPF interface `ogstun` (`10.45.0.1`).

---

## 2. Interfaces and Procedures

| Interface | Endpoints | Protocol stack | Specification | Procedures observed | Status |
|---|---|---|---|---|---|
| **N1** | UE – AMF | 5GMM / 5GSM over NGAP | TS 24.501 | Registration Request / Accept / Complete, Authentication, Security Mode (128-5G-IA2, 5G-EA0), PDU Session Establishment Request / Accept, Service Request / Accept | Verified |
| **N2** | gNodeB 1 / gNodeB 2 – AMF | NGAP over SCTP 38412 | TS 38.413 | NG Setup, Initial UE Message, Initial Context Setup, PDU Session Resource Setup, UE Context Release | Verified; handover procedures not supported by UERANSIM |
| **N3** | gNodeB 1 / gNodeB 2 – UPF | GTP-U v1 over UDP 2152 | TS 29.281, TS 38.415 | Encapsulation with PDU Session Container (QFI 1), one tunnel per session, transfer of the downlink tunnel from gNodeB 1 to gNodeB 2 | Verified |
| **N4** | SMF – UPF | PFCP over UDP 8805 | TS 29.244 | Session Establishment (PDR, FAR, QER), Session Modification (gNodeB tunnel, `BUFF` + `NOCP` in CM-IDLE), Session Deletion | Verified |
| **N6** | UPF – DN | IPv4 | TS 23.501 | Traffic terminated at `ogstun` | Not evaluated |
| **SBI** | NRF, AMF, SMF, AUSF, UDM, UDR, PCF, BSF | HTTP/2 without TLS, TCP 7777, JSON | TS 29.500, TS 29.509, TS 29.503 | NF registration and discovery, `Nausf_UEAuthentication`, `Nudm_UEAU`, `Nsmf_PDUSession` | Verified; transport without TLS |

---

## 3. Results

| Area | Metric or test | Result | Source |
|---|---|---|---|
| Infrastructure | Containers | 14 (9 NFs, MongoDB, WebUI, 2 gNodeBs, UE) | `docker-compose.yaml` |
| Registration | Initial registration and PDU sessions | `MM-REGISTERED/NORMAL-SERVICE`; both sessions `PS-ACTIVE` | `verify_attach.sh`; `5g_sa_registration.pcap`, frames 1336–1694 |
| User plane | ICMP RTT UE – UPF without load | 1–2 ms | `verify_attach.sh`; `5g_sa_qos_differentiation.pcap` |
| Session-AMBR | TCP goodput, session `internet` (AMBR 50 / 100 Mbit/s), no traffic control | 56.77 ± 0.37 Mbit/s UL; 113.85 ± 0.79 Mbit/s DL | `results/qos/20261119T165329Z/` |
| FIFO bottleneck (20 Mbit/s) | Session `ims` (5QI 7) under bulk load on `internet` | RTT 58.34 ± 14.72 ms (maximum 88.9 ms); jitter 10.08 ± 1.02 ms | `results/qos/20261119T165329Z/` |
| Priority bottleneck (20 Mbit/s) | Session `ims` (5QI 7) under the same load | RTT 1.39 ± 0.07 ms (maximum 4.95 ms); jitter 0.32 ± 0.02 ms; bulk throughput on `internet` 18.76 ± 0.10 Mbit/s | `results/qos/20261119T165329Z/` |
| Mobility | Idle-mode mobility gNodeB 1 → gNodeB 2 | Service Request through gNodeB 2; downlink tunnel moved to `10.5.0.101`; UE addresses preserved; user plane of session 1 reactivated | `5g_sa_idle_mobility.pcap`, frames 486–656 |
| 5G-AKA | Recomputed values compared with the capture | 8 of 8 equal | `audit_security.sh` |
| Bidding-down | UE security capabilities sent and replayed | 32 bits identical | `audit_security.sh` |
| Negative authentication | Unknown SUCI submitted to the AUSF | HTTP 404 | `audit_security.sh` |
| Security configuration | Findings | Null-scheme SUCI; NAS null ciphering; SBI without TLS | [security-audit.md](security-audit.md), Section 6 |

A second, independent QoS run (`results/qos/20261119T165912Z/`) produced the same results within the reported dispersion.

---

## 4. Packet Captures

| File | Size | Frames | Contents |
|---|---|---|---|
| [5g_sa_registration.pcap](../captures/5g_sa_registration.pcap) | 517 kB | 2,667 | NG Setup, registration (null-scheme SUCI), SBI 5G-AKA exchange, authentication, security mode, Registration Accept, PDU session establishment, PFCP, GTP-U |
| [5g_sa_registration_annotated.pcapng](../captures/5g_sa_registration_annotated.pcapng) | 567 kB | 2,667 | The same trace with 23 frame comments (`frame.comment`) |
| [5g_sa_qos_differentiation.pcap](../captures/5g_sa_qos_differentiation.pcap) | 109 kB | 714 | Sessions `internet` (5QI 9, QER 50/100 Mbit/s) and `ims` (5QI 7, QER 1/1 Gbit/s) with separate GTP-U tunnels |
| [5g_sa_idle_mobility.pcap](../captures/5g_sa_idle_mobility.pcap) | 112 kB | 686 | NG Setup of both gNodeBs, UE Context Release, Service Request through gNodeB 2, PFCP downlink update, GTP-U through both gNodeBs |

---

## 5. Limitations

* Connected-mode mobility (handover) is not supported by the RAN emulator.
* The scheduling effect of the 5QI is emulated with `tc` and does not characterise the behaviour of Open5GS or UERANSIM.
* The upper throughput limit of the `ims` session is not measurable, because the simulated radio link fails at lower rates.
* After the Service Request through gNodeB 2, only the user plane of PDU session 1 is reactivated in the captured trace.
* The security configuration (null-scheme SUCI, NAS null ciphering, SBI without TLS) is specific to the laboratory ([ADR-005](adr/0005-laboratory-security-configuration.md)).

---

## 6. Demonstration Procedure

1. Complete verification:
   ```bash
   ./scripts/run_all_verifications.sh
   ```
2. State of the containers, the UE, the cells in coverage and the PDU sessions:
   ```bash
   docker compose --profile ueransim ps
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status"
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "coverage"
   docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "ps-list"
   ```
3. QoS experiments (approximately 3 minutes):
   ```bash
   ./scripts/benchmark_qos.sh
   ```
4. Idle-mode mobility:
   ```bash
   ./scripts/verify_mobility.sh
   ```
5. Security assessment:
   ```bash
   ./scripts/audit_security.sh
   ```
6. Annotated capture in Wireshark, with the NAS-5GS preference "Try to detect and decode 5G-EA0 ciphered messages" enabled:
   ```bash
   open -a Wireshark captures/5g_sa_registration_annotated.pcapng
   ```
