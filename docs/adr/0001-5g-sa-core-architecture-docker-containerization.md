# ADR-001: Adoption of 5G Standalone (SA) Architecture and Docker Containerization

* **Status**: Accepted
* **Date**: 2026-11-05
* **Author**: Antonio Nascimento
* **Context**: Practical Work 2 (TP2) — Redes e Serviços de Comunicações Móveis (RSCM) 2026/2027

---

## 1. Context and Problem Statement

Following the completion of Practical Work 1 (TP1) focused on AT command Hayes emulation and modem interfaces, Practical Work 2 (TP2) requires building, operating, and analyzing an end-to-end cellular telecommunications network. 

The laboratory environment must:
1. Run without physical radio hardware (hardware-free emulation).
2. Faithfully represent real-world cellular carrier architectures (3GPP Release 16/17).
3. Allow packet-level inspection of signaling protocols (NGAP, NAS, PFCP, GTP-U, HTTP/2 SBI).
4. Run reproducibly on developer workstations with a minimum of 8 GB RAM.

We must decide whether to adopt a 5G Non-Standalone (NSA, Option 3x) or 5G Standalone (SA, Option 2) topology, and determine the virtualization strategy (bare-metal installation, monolithic Virtual Machines, or containerized microservices).

---

## 2. Decision Drivers

* **Protocol Alignment**: Fulfill all learning objectives of UTAD RSCM Practical Work 2 (signaling inspection, 5QI QoS, intra-AMF handover, 5G-AKA authentication).
* **Isolation and Modularity**: Each 3GPP Network Function (AMF, SMF, UPF, AUSF, UDM, UDR, PCF, NRF) should operate independently, mirroring a cloud-native Service-Based Architecture (SBA).
* **Determinism and Reproducibility**: Network addresses, routing tables, and interface bindings must be static and predictable across evaluation environments.
* **Resource Footprint**: The solution must run reliably within the specified 8 GB to 16 GB RAM envelope without overwhelming the host CPU.

---

## 3. Considered Options

1. **Option A: 5G Non-Standalone (NSA) with Legacy EPC (4G LTE Core)**
   * *Pros*: Closer to early 2019-2020 commercial deployments.
   * *Cons*: Requires running an eNodeB, MME, SGW, and PGW alongside 5G gNodeB. Significantly higher RAM footprint and protocol complexity without pedagogical benefit for modern 5G core learning.
2. **Option B: Full Virtual Machines (e.g., Vagrant / VirtualBox / VMware)**
   * *Pros*: Direct access to Linux kernel modules.
   * *Cons*: High memory overhead (>12 GB RAM), slow startup times, difficult to orchestrate multi-node signaling traces.
3. **Option C (Selected): 5G Standalone (SA) Core via Docker Compose with Open5GS and UERANSIM**
   * *Pros*: Native microservice separation adhering to 3GPP SBA; lightweight container execution; deterministic bridge networking with static IPs; full support for Wireshark packet capture on virtual bridges.

---

## 4. Decision Outcome

We decided to implement **Option C: 5G Standalone (SA, 3GPP Option 2)** orchestrated via **Docker Compose**:

* **Core Network**: **Open5GS** (Release 16 compliant C-based implementation) decomposed into individual containerized Network Functions:
  * Control Plane: AMF, SMF, AUSF, UDM, UDR, PCF, NRF.
  * User Plane: UPF with TUN interface (`ogstun`) and `NET_ADMIN` capabilities for GTP-U tunneling.
  * Subscriber Store: MongoDB container interfacing through UDR.
* **Radio Access Network (RAN) & UE Emulation**: **UERANSIM** running in dedicated containers:
  * `ueransim-gnb`: Emulates 5G NR base station, terminating N2 (NGAP/SCTP) towards AMF and N3 (GTP-U) towards UPF.
  * `ueransim-ue`: Emulates 5G User Equipment, performing 5G-AKA Milenage authentication and establishing PDU sessions.
* **Deterministic IP Subnet**: Dedicated bridge network `5g_sa_net` (`10.5.0.0/16`) assigning fixed IP addresses to every entity, eliminating DNS race conditions during container bootstrapping.

---

## 5. Consequences

### Positive
* **Full Observability**: All inter-NF HTTP/2 REST calls and N2/N3 traffic travel across `5g_sa_net`, allowing Wireshark / `tshark` captures on a single bridge interface.
* **Rapid Bootstrapping**: Complete 5G core boots in under 10 seconds.
* **Clean Decoupling**: RAN and Core are isolated, enabling testing of multi-gNB topologies and mobility (intra-AMF handover) in Week 13 without reconfiguring core NFs.

### Negative / Tradeoffs
* **Kernel Device Requirements**: UPF and UE require Linux TUN/TAP devices (`/dev/net/tun`) and elevated capabilities (`cap_add: [NET_ADMIN]`). Docker Desktop on macOS must provide Linux VM support for TUN devices.
* **SCTP Transport**: The AMF relies on SCTP port `38412` for NGAP signaling, requiring Docker network bridges to forward SCTP packets cleanly.
