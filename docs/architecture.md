# Architecture and Technical Specification

---

## 1. Overview

The platform implements a **5G Standalone (SA) network, 3GPP deployment Option 2**: a 5G Core (5GC) with a Service-Based Architecture (SBA) and an NG-RAN, without an LTE anchor. In contrast with Non-Standalone (NSA, Option 3x) deployments, where the gNodeB acts as a secondary node of an eNodeB connected to the EPC, every control-plane procedure is handled by 5GC network functions (NFs). The motivation for this choice is recorded in [ADR-001](adr/0001-5g-sa-core-architecture-docker-containerization.md).

```
                 +--------------------------------------------------------------------------+
                 |                     Service-Based Interfaces (HTTP/2, TCP 7777)          |
                 |   Nnrf    Namf    Nsmf    Nausf    Nudm    Nudr    Npcf    Nbsf           |
                 +----+-------+-------+-------+--------+-------+-------+-------+--------------+
                      |       |       |       |        |       |       |       |
                   +--+--+ +--+--+ +--+--+ +--+--+  +--+--+ +--+--+ +--+--+ +--+--+
                   | NRF | | AMF | | SMF | |AUSF |  | UDM | | UDR | | PCF | | BSF |
                   +-----+ +--+--+ +--+--+ +-----+  +-----+ +--+--+ +--+--+ +-----+
                              |       | N4 (PFCP)                  |       |
                   N1 (NAS)   |       |                          +-+-------+-+
   +----+ <-------------------+    +--+--+                       |  MongoDB  |
   | UE |                     |    | UPF |                       +-----------+
   +-+--+                N2   |    +--+--+
     |                 (NGAP) |       | N3 (GTP-U)
     | Uu (simulated)         |       |
     |         +-------------+-+------+-+
     +-------> | gNodeB 1 | gNodeB 2    |   NG-RAN (UERANSIM)
               +------------------------+
               | gNodeB A | gNodeB B    |   NG-RAN + UE for handover (PacketRusher)
               +------------------------+
```

---

## 2. 5G Core Network Functions

| NF | Name | Role in the platform | Interfaces |
|---|---|---|---|
| **AMF** | Access and Mobility Management Function | Terminates N2 (NGAP) and N1 (NAS); performs registration, connection and mobility management; acts as SEAF in 5G-AKA; applies NAS integrity protection and ciphering. | N1, N2 (SCTP 38412), Namf |
| **SMF** | Session Management Function | Manages PDU sessions, allocates UE IPv4 addresses per DNN, selects and controls the UPF. | N4 (PFCP, UDP 8805), Nsmf |
| **UPF** | User Plane Function | Encapsulates and decapsulates GTP-U, applies the packet detection, forwarding and QoS enforcement rules received over N4, and terminates the UE traffic on the TUN interface `ogstun`. | N3 (GTP-U, UDP 2152), N4, N6 |
| **NRF** | Network Repository Function | Registration and discovery of NF instances. | Nnrf |
| **AUSF** | Authentication Server Function | Home-network authentication in 5G-AKA: computes HXRES\*, verifies RES\*, derives K<sub>SEAF</sub>. | Nausf |
| **UDM** | Unified Data Management | Generates authentication vectors (Milenage) and provides subscription data; de-conceals the SUCI when a non-null protection scheme is used. | Nudm |
| **UDR** | Unified Data Repository | Access to subscription data stored in MongoDB. | Nudr |
| **PCF** | Policy Control Function | Provides session management policies (5QI, ARP, Session-AMBR) to the SMF from the subscription data. | Npcf |
| **BSF** | Binding Support Function | Stores the binding between a PDU session and the PCF serving it (TS 29.521); required by the Open5GS 2.7.0 PCF. | Nbsf |

The WebUI and MongoDB are support components and are not 3GPP network functions.

---

## 3. NG-RAN and User Equipment (UERANSIM and PacketRusher)

| Element | Configuration | Function |
|---|---|---|
| **gNodeB 1** (`ueransim-gnb`) | `10.5.0.100`, NCI `0x000000010`, gNB ID `0x00000001` (32 bits), TAC 1 | NGAP association with the AMF and GTP-U endpoint towards the UPF |
| **gNodeB 2** (`ueransim-gnb2`) | `10.5.0.101`, NCI `0x000000020`, gNB ID `0x00000002` (32 bits), TAC 1 | Second cell of the same tracking area, used for mobility tests |
| **UE** (`ueransim-ue`) | SUPI `imsi-999700000000001`, IMEISV `4370816125816151`, search list `10.5.0.100`, `10.5.0.101` | Registration, 5G-AKA, two PDU sessions on the TUN interfaces `uesimtun0` and `uesimtun1` |
| **gNodeB A / gNodeB B and UE** (`packetrusher`) | gNB IDs `000101` / `000102` (24 bits), `10.5.0.120` / `10.5.0.121`, TAC 1; SUPI `imsi-999700000000002`, DNN `internet` | Xn and N2 handover between the two gNodeBs (compose profile `handover`, [ADR-006](adr/0006-connected-mode-handover-with-packetrusher.md)) |

| PDU session | DNN | Address pool | UE interface | 5QI | ARP | Session-AMBR (UL / DL) |
|---|---|---|---|---|---|---|
| 1 | `internet` | `10.45.0.0/24` | `uesimtun0` | 9 (Non-GBR) | 8 | 50 / 100 Mbit/s |
| 2 | `ims` | `10.45.1.0/24` | `uesimtun1` | 7 (Non-GBR) | 1 | 1 / 1 Gbit/s |

Both 5QIs are Non-GBR because each value is the default 5QI of its session, and TS 23.501 clause 5.7.2.7 requires the subscribed default 5QI to be Non-GBR. The rationale for two sessions is given in [ADR-002](adr/0002-qos-differentiation-with-two-pdu-sessions.md).

---

## 4. Network and Protocol Parameters

| Parameter | Value | Configuration file |
|---|---|---|
| PLMN | MCC 999, MNC 70 (test network) | all |
| GUAMI | PLMN 999-70, AMF Region ID 2, AMF Set ID 1 | `amf.yaml` |
| TAI | PLMN 999-70, TAC 1 | `amf.yaml`, gNodeB files |
| S-NSSAI | SST 1, no SD | `amf.yaml`, `smf.yaml`, UE file |
| NAS integrity order | NIA2, NIA1, NIA0 | `amf.yaml` |
| NAS ciphering order | NEA0, NEA1, NEA2 | `amf.yaml` ([ADR-005](adr/0005-laboratory-security-configuration.md)) |
| SUCI protection scheme | Null scheme (no home network public key in the UE) | `open5gs-ue.yaml` ([ADR-005](adr/0005-laboratory-security-configuration.md)) |
| SBI transport | HTTP/2 without TLS (h2c), TCP 7777 | all NF files |

---

## 5. Addressing Plan

All containers are attached to the bridge `5g_sa_net` (`10.5.0.0/16`, gateway `10.5.0.1`) with static addresses, so captures and scripts can identify each entity by its IP address.

| Container | Address | Service ports | Published on the host |
|---|---|---|---|
| `mongodb` | `10.5.0.2` | 27017/tcp | `127.0.0.1:27017` |
| `open5gs-nrf` | `10.5.0.10` | 7777/tcp | — |
| `open5gs-amf` | `10.5.0.20` | 7777/tcp, 38412/sctp | `38412/sctp` |
| `open5gs-smf` | `10.5.0.30` | 7777/tcp, 8805/udp | — |
| `open5gs-upf` | `10.5.0.40` | 8805/udp, 2152/udp | `2152/udp` |
| `open5gs-ausf` | `10.5.0.50` | 7777/tcp | — |
| `open5gs-udm` | `10.5.0.60` | 7777/tcp | — |
| `open5gs-udr` | `10.5.0.70` | 7777/tcp | — |
| `open5gs-pcf` | `10.5.0.80` | 7777/tcp | — |
| `open5gs-bsf` | `10.5.0.85` | 7777/tcp | — |
| `open5gs-webui` | `10.5.0.90` | 9999/tcp | `127.0.0.1:9999` |
| `ueransim-gnb` | `10.5.0.100` | NGAP client, GTP-U 2152/udp | — |
| `ueransim-gnb2` | `10.5.0.101` | NGAP client, GTP-U 2152/udp | — |
| `ueransim-ue` | `10.5.0.110` | simulated radio link | — |
| `packetrusher` | `10.5.0.120`, `10.5.0.121` | NGAP client, GTP-U 2152/udp (two gNodeBs) | — |

---

## 6. Principal Procedures

The values in brackets refer to the reference capture `captures/5g_sa_registration.pcap`; the message sequence is analysed in [signaling-analysis.md](signaling-analysis.md).

1. **NG Setup.** The gNodeB establishes an SCTP association with the AMF on port 38412 and exchanges `NGSetupRequest` / `NGSetupResponse` (frames 919/921).
2. **Initial registration and 5G-AKA.** The UE sends a `Registration Request` with its SUCI (frame 1336). The AMF requests authentication from the AUSF, which obtains a 5G HE authentication vector from the UDM; the UDM reads K and OPc through the UDR. The UE verifies AUTN and answers with RES\*, which the AUSF compares with XRES\* before returning K<sub>SEAF</sub> and the SUPI to the AMF (frames 1472–1504).
3. **NAS security context.** The AMF sends `Security Mode Command` selecting 128-5G-IA2 and 5G-EA0 (frame 1506); the UE answers with `Security Mode Complete` (frame 1509). The AMF provides K<sub>gNB</sub> to the gNodeB in `InitialContextSetupRequest`, which also carries the `Registration Accept` (frame 1612).
4. **PDU session establishment.** The UE requests a session for DNN `internet` (frame 1621). The SMF allocates `10.45.0.5`, creates the PFCP session in the UPF (frames 1663/1664), and the AMF requests radio and N3 resources from the gNodeB with `PDUSessionResourceSetupRequest` (frame 1685). The gNodeB downlink tunnel endpoint is then installed in the UPF (frame 1694).
5. **User plane.** IP packets from `uesimtun0` are carried in GTP-U between the gNodeB and the UPF (frames 1720–2439) and terminate at `ogstun` (`10.45.0.1`).

---

## 7. References

* Open5GS documentation: <https://open5gs.org/open5gs/docs/>
* UERANSIM documentation: <https://github.com/aligungr/UERANSIM/wiki>
* PacketRusher documentation: <https://github.com/HewlettPackard/PacketRusher>
* 3GPP TS 23.501 (system architecture), TS 23.502 (procedures), TS 24.501 (NAS), TS 29.244 (PFCP), TS 29.281 (GTP-U), TS 29.521 (BSF), TS 33.501 (security), TS 38.413 (NGAP).
