# 5G Standalone (SA) Architecture and Technical Specification

Course: **Redes e Serviços de Comunicações Móveis (RSCM)**  
Institution: **Universidade de Trás-os-Montes e Alto Douro (UTAD)** — 2026/2027  
Academic Level: Master in Informatics Engineering (MEI) / Degree in Informatics Engineering (LEI)

---

## 1. High-Level Architecture Topology

Practical Work 2 implements a complete **5G Standalone (SA, 3GPP Option 2)** network. Unlike 5G Non-Standalone (NSA) architectures that rely on an LTE Evolved Packet Core (EPC) and an eNodeB master anchor, 5G SA operates exclusively with a native 5G Core (5GC) and Next-Generation Radio Access Network (NG-RAN).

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

---

## 3. Emulated Radio Access Network (UERANSIM)

* **gNodeB (`ueransim-gnb`)**:
  * Emulates a 5G NR base station.
  * Connects to **AMF** over SCTP (`10.5.0.20:38412`) for control-plane signaling (NGAP).
  * Connects to **UPF** over GTP-U (`10.5.0.40:2152`) for user-plane data forwarding.
* **User Equipment (`ueransim-ue`)**:
  * Emulates a 5G mobile terminal with a virtual SIM card.
  * Configured with test SUPI (`imsi-999700000000001`), Milenage root key ($K$), and Operator Code ($OP_c$).
  * Creates virtual TUN interface (`uesimtun0`) once the PDU session is established, receiving an IPv4 address in subnet `10.45.0.0/16`.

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
| `open5gs-webui`| `webui` | `10.5.0.90` | `9999/tcp` | Operator Web Portal |
| `ueransim-gnb` | `gnb` | `10.5.0.100` | — | Emulated 5G Base Station |
| `ueransim-ue` | `ue` | `10.5.0.110` | — | Emulated User Equipment |
