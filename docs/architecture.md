# 5G Standalone (SA) Architecture and Technical Specification

---

## 1. High-Level Architecture Topology

This platform implements a complete **5G Standalone (SA, 3GPP Option 2)** network. Unlike 5G Non-Standalone (NSA) architectures that rely on an LTE Evolved Packet Core (EPC) and an eNodeB master anchor, 5G SA operates exclusively with a native 5G Core (5GC) and Next-Generation Radio Access Network (NG-RAN).

```
                      +-------------------------------------------------------+
                      |                   Service-Based Interface (SBI)       |
                      |            Namf / Nsmf / Nnrf / Nausf / Nudm / Npcf   |
                      +-------+-----------+---------+---------+--------+------+
                              |           |         |         |        |
                           +--+--+     +--+--+   +--+--+   +--+--+  +--+--+
                           | AMF |     | SMF |   | NRF |   | AUSF|  | PCF |
                           +--+--+     +--+--+   +-----+   +-----+  +-----+
                              |           |                   |
                        N2    |        N4 | PFCP              |
                     (NGAP)   |           |                   |
                              |        +--+--+             +--+--+
   +----+     N1 (NAS)        |        | UPF |             | UDM |
   | UE | <-------------------+        +--+--+             +--+--+
   +----+                                 |                   |
      ^                                N3 | GTP-U             |
      |   Uu                              |                +--+--+
      +--------> +--------+ <-------------+                | UDR |
                 |  gNB   |                                +--+--+
                 +--------+                                   |
                  (NG-RAN)                                 +--+------+
                                                           | MongoDB |
                                                           +---------+
```

---

## 2. 3GPP Network Functions (5GC)

| Function | Name | Role & 3GPP Specification | Interface / Protocols |
|---|---|---|---|
| **AMF** | Access and Mobility Management Function | Core entry point for all control plane signaling. Handles UE registration, reachability, connection management, and terminates NAS ciphering/integrity. | **N1** (NAS), **N2** (NGAP over SCTP 38412), **Namf** (HTTP/2 SBI) |
| **SMF** | Session Management Function | Manages PDU session state, IP address allocation, and controls UPF data forwarding policies. | **N4** (PFCP over UDP 8805), **Nsmf** (HTTP/2 SBI) |
| **UPF** | User Plane Function | High-throughput data-plane forwarding. Encapsulates/decapsulates GTP-U packets and routes traffic to external Data Networks (DN). | **N3** (GTP-U over UDP 2152), **N4** (PFCP), **N6** (IP to DN) |
| **NRF** | Network Repository Function | Service broker providing registration, status monitoring, and discovery for all SBA microservices. | **Nnrf** (HTTP/2 SBI on port 7777) |
| **UDM** | Unified Data Management | Generates 5G-AKA authentication vectors, manages subscriber profiles and session authorization. | **Nudm** (HTTP/2 SBI) |
| **UDR** | Unified Data Repository | Persistence layer adapter interfacing with the database backend (MongoDB) for subscriber data storage. | **Nudr** (HTTP/2 SBI), MongoDB wire protocol |
| **AUSF** | Authentication Server Function | Validates 5G-AKA Milenage authentication tokens from the UE and authenticates the subscriber to the core. | **Nausf** (HTTP/2 SBI) |
| **PCF** | Policy Control Function | Enforces Quality of Service (QoS) rules, 5QI parameters, and network slice traffic policies. | **Npcf** (HTTP/2 SBI) |
| **BSF** | Binding Support Function | Binds PDU session IDs and IP addresses to the serving PCF instance (3GPP TS 29.521). | **Nbsf** (HTTP/2 SBI on port 7777) |

---

## 3. Emulated Radio Access Network (UERANSIM)

* **Primary gNodeB (`ueransim-gnb`)**:
  * Emulates the primary 5G NR base station (`10.5.0.100`, NCI `0x000000010`, TAC `1`).
  * Connects to **AMF** over SCTP (`10.5.0.20:38412`) for control-plane signaling (NGAP) and to **UPF** over GTP-U (`10.5.0.40:2152`) for user-plane data forwarding.
* **Secondary gNodeB (`ueransim-gnb2`)**:
  * Emulates a second 5G NR base station (`10.5.0.101`, NCI `0x000000020`, TAC `1`) enabling multi-cell coverage, idle-mode cell reselection, and N2/N3 path switchover.
* **User Equipment (`ueransim-ue`)**:
  * Emulates a 5G mobile terminal with a virtual USIM card.
  * Configured with test SUPI (`imsi-999700000000001`), Milenage root key ($K$), and Operator Code ($OP_c$).
  * Establishes two concurrent QoS-differentiated virtual TUN interfaces:
    * `uesimtun0` (`10.45.0.0/24`): DNN `internet` (**5QI 9** Best-Effort MBB, ARP Priority 8, Session-AMBR `100 Mbps DL / 50 Mbps UL`).
    * `uesimtun1` (`10.45.1.0/24`): DNN `ims` (**5QI 1** Real-Time Conversational Voice, ARP Priority 1, Session-AMBR `1 Gbps DL / 1 Gbps UL`).

---

## 4. Deterministic IP Addressing Scheme

| Container | Hostname / Service | Subnet IP | Exposed Ports | Purpose |
|---|---|---|---|---|
| `mongodb` | `mongodb` | `10.5.0.2` | `27017/tcp` | Subscriber Database |
| `open5gs-nrf` | `nrf` | `10.5.0.10` | `7777/tcp` | SBI Service Discovery |
| `open5gs-amf` | `amf` | `10.5.0.20` | `38412/sctp` | N2 (NGAP) & N1 (NAS) |
| `open5gs-smf` | `smf` | `10.5.0.30` | `8805/udp` | N4 (PFCP) Controller |
| `open5gs-upf` | `upf` | `10.5.0.40` | `2152/udp` | N3 (GTP-U) Data Plane |
| `open5gs-ausf` | `ausf` | `10.5.0.50` | `7777/tcp` | 5G-AKA Authentication |
| `open5gs-udm` | `udm` | `10.5.0.60` | `7777/tcp` | Subscriber Management |
| `open5gs-udr` | `udr` | `10.5.0.70` | `7777/tcp` | Data Repository Adapter |
| `open5gs-pcf` | `pcf` | `10.5.0.80` | `7777/tcp` | Policy and 5QI QoS Rules |
| `open5gs-bsf` | `bsf` | `10.5.0.85` | `7777/tcp` | Binding Support Function (BSF) |
| `open5gs-webui`| `webui` | `10.5.0.90` | `9999/tcp` | Operator Web Portal |
| `ueransim-gnb` | `gnb` | `10.5.0.100` | — | Primary 5G Base Station (NCI `0x10`) |
| `ueransim-gnb2`| `gnb2` | `10.5.0.101` | — | Secondary 5G Base Station (NCI `0x20`) |
| `ueransim-ue` | `ue` | `10.5.0.110` | — | Emulated User Equipment (Dual-Session) |

---

## 5. Control Plane Interaction Flow

1. **Initial RRC & NGAP Setup**:
   * `ueransim-gnb` establishes an SCTP association with `open5gs-amf` on port `38412`.
   * An `NGSetupRequest` is sent by the gNodeB and answered with `NGSetupResponse` by the AMF.
2. **UE Registration & 5G-AKA Authentication**:
   * `ueransim-ue` initiates NAS `Registration Request` via the gNodeB over the N1/N2 interface.
   * `open5gs-amf` requests authentication vectors from `open5gs-ausf` via HTTP/2 SBI.
   * `open5gs-ausf` delegates Milenage vector generation to `open5gs-udm` (which fetches subscription keys from MongoDB via `open5gs-udr`).
   * An `Authentication Request` is delivered to the UE, verified using root key $K$ and $OP_c$, and answered with `Authentication Response`.
   * Once validated, `Security Mode Command` negotiates ciphering (NEA) and integrity (NIA) algorithms.
3. **PDU Session Establishment**:
   * The UE requests a PDU session (`PDU Session Establishment Request`) for DNN `internet` on S-NSSAI SST `1`.
   * `open5gs-amf` contacts `open5gs-smf` to allocate an IP address (`10.45.0.2`).
   * `open5gs-smf` configures packet forwarding on `open5gs-upf` via N4 (PFCP).
   * A GTP-U tunnel is established between `open5gs-upf` (port `2152`) and `ueransim-gnb`.
   * The UE creates the virtual tunnel interface `uesimtun0` to forward user-plane IP traffic to the Data Network.

---

## 6. Technical References & Specifications

* **Open5GS Core Documentation**: https://open5gs.org/open5gs/docs/
* **Nick vs Networking 5G Guide**: https://nickvsnetworking.com/my-first-5g-core-open5gs-and-ueransim/
* **Rahasak 5G Lab Architecture**: https://medium.com/rahasak/5g-core-network-setup-with-open5gs-and-ueransim-cd0e77025fd7
* **3GPP Standards**: TS 23.501, TS 38.413, TS 24.501, TS 33.501, TS 29.244.

