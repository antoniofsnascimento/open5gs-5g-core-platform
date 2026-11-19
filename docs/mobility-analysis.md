# 5G Standalone (SA) Multi-gNodeB Mobility & N2/N3 Path Switchover Analysis

---

## 1. 3GPP 5G Mobility & Connection Management Architecture

In 3GPP 5G Standalone (TS 23.501 § 5.3), terminal mobility and radio connection lifecycle are governed by two independent state machines maintained between the UE and the AMF:

* **Registration Management (RM) States**:
  * `RM-DEREGISTERED`: The UE is not registered with the 5G Core.
  * `RM-REGISTERED`: The UE is authenticated (5G-AKA), holds a valid **5G-GUTI** (Globally Unique Temporary Identifier) and security context ($K_{\text{AMF}}$), and can maintain active PDU sessions across base station transitions.
* **Connection Management (CM) States**:
  * `CM-CONNECTED` (`RRC-CONNECTED`): The UE has an active N1/N2 signaling connection (`AMF-UE-NGAP-ID` and `RAN-UE-NGAP-ID`) and active N3 GTP-U user-plane tunnels between the serving gNodeB and UPF.
  * `CM-IDLE` (`RRC-IDLE`): The radio signaling connection and N3 downlink GTP-U F-TEID binding are released (`AN Release`, 3GPP TS 23.502 § 4.2.6), while the UE's IP addresses, PDU session contexts in SMF/UPF, and 5G-GUTI remain preserved. The UPF transitions its Downlink Forwarding Action Rule (FAR) to **Buffering (`BUFF`)** mode until the UE wakes or moves to a new cell.

### 1.1 Multi-gNodeB Network Topology

```
                                   +-----------------------+
                                   |     Open5GS AMF       |
                                   |   10.5.0.20:38412     |
                                   +-----+-----------+-----+
                                         |           |
                    N2 (SCTP/NGAP)       |           |       N2 (SCTP/NGAP)
              +--------------------------+           +--------------------------+
              |                                                                 |
              v                                                                 v
+---------------------------+                                     +---------------------------+
|   Primary gNodeB (gNB1)   |                                     |  Secondary gNodeB (gNB2)  |
|      ueransim-gnb         |                                     |      ueransim-gnb2        |
|  • IP:  10.5.0.100        |                                     |  • IP:  10.5.0.101        |
|  • NCI: 0x000000010       |                                     |  • NCI: 0x000000020       |
|  • TAC: 1 (PLMN 999-70)   |                                     |  • TAC: 1 (PLMN 999-70)   |
+-------------+-------------+                                     +-------------+-------------+
              |  \                                                           /  |
              |   \  N3 GTP-U (Before Switchover)    N3 GTP-U (After Switch) /  |
              |    +-----------------------+       +------------------------+   |
              |                            |       |                            |
              | Uu (Cell 1)                v       v                Uu (Cell 2) |
              |                     +------+-------+------+                     |
              |                     |     Open5GS UPF     |                     |
              |                     |   10.5.0.40:2152    |                     |
              |                     | (ogstun 10.45.0.1)  |                     |
              |                     +---------------------+                     |
              |                                                                 |
              +------------------> +-----------------------+ <------------------+
                                   |      UERANSIM UE      |
                                   |  (10.5.0.110 / Multi) |
                                   |  • GUTI: 0xc000007a   |
                                   |  • uesimtun0: 5QI 9   |
                                   |  • uesimtun1: 5QI 1   |
                                   +-----------------------+
```

---

## 2. End-to-End Mobility & N3 Tunnel Switchover Sequence

The following diagram illustrates the complete signaling flow captured in [5g_sa_mobility_handover.pcap](../captures/5g_sa_mobility_handover.pcap):

```mermaid
sequenceDiagram
    autonumber
    participant UE as UERANSIM UE
    participant gNB1 as gNodeB 1 (10.5.0.100)
    participant gNB2 as gNodeB 2 (10.5.0.101)
    participant AMF as Open5GS AMF (10.5.0.20)
    participant SMF as Open5GS SMF (10.5.0.30)
    participant UPF as Open5GS UPF (10.5.0.40)

    Note over UE,UPF: Phase A: Initial Attachment & Data Flow via gNodeB 1 (NCI 0x10)
    gNB1->>AMF: NGSetupRequest (gNB-ID=0x10, TAC=1)
    AMF-->>gNB1: NGSetupResponse
    UE->>gNB1: 5G-AKA Registration & Dual PDU Session Setup (IPs: 10.45.0.12, 10.45.1.12)
    UE->>gNB1: ICMP Echo Request (10.45.0.12 -> 10.45.0.1)
    gNB1->>UPF: N3 GTP-U (Src=10.5.0.100, Dst=10.5.0.40, TEID=0x0000f8a1)
    UPF-->>gNB1: N3 GTP-U (Src=10.5.0.40, Dst=10.5.0.100, TEID=0x00000001)

    Note over gNB2,AMF: Phase B: Secondary Base Station Activation (NCI 0x20)
    gNB2->>AMF: NGSetupRequest (gNB-ID=0x20, TAC=1)
    AMF-->>gNB2: NGSetupResponse
    gNB2-->>UE: MIB / SIB1 Broadcast (Cell 2 Detected in Coverage at -1 dBm)

    Note over UE,UPF: Phase C: AN Release / N2 UE Context Release (CM-CONNECTED -> CM-IDLE)
    gNB1->>AMF: NGAP UEContextReleaseRequest (Cause: RadioNetwork=unspecified)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (upCnxState: DEACTIVATED)
    SMF->>UPF: N4 PFCP Session Modification Request (Clear gNB1 DL F-TEID, Enable Buffering)
    UPF-->>SMF: N4 PFCP Session Modification Response
    AMF->>gNB1: NGAP UEContextReleaseCommand
    gNB1->>UE: RRCRelease (UE transitions to CM-IDLE / RRC-IDLE; PDU Sessions Preserved)
    gNB1-->>AMF: NGAP UEContextReleaseComplete

    Note over UE,UPF: Phase D: Cell Reselection & NAS Service Request via gNodeB 2 (10.5.0.101)
    UE->>UE: Cell Reselection (3GPP TS 38.304): Select Cell 2 (gNB2 NCI 0x20)
    UE->>gNB2: RRC Setup & NAS Service Request (5G-S-TMSI=0xc000007a, UplinkDataStatus: PSI[1]=1)
    gNB2->>AMF: NGAP InitialUEMessage [NAS: Service Request (RRCEstablishmentCause=mo-Data)]
    AMF->>gNB2: NGAP InitialContextSetupRequest (New KgNB, Service Accept, PDU Session 1 Setup)
    gNB2-->>AMF: NGAP InitialContextSetupResponse (gNB2 GTP-U IP=10.5.0.101, DL TEID=0x00000001)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (Bind New gNB2 N3 Tunnel Endpoint)
    SMF->>UPF: N4 PFCP Session Modification Request (Update FAR Outer Header to 10.5.0.101)
    UPF-->>SMF: N4 PFCP Session Modification Response

    Note over UE,UPF: Phase E: Post-Switchover User-Plane Forwarding via gNodeB 2 (Zero IP Change)
    UE->>gNB2: ICMP Echo Request (Same UE IP: 10.45.0.12 -> 10.45.0.1)
    gNB2->>UPF: N3 GTP-U (Src=10.5.0.101, Dst=10.5.0.40, TEID=0x0000f8a1)
    UPF-->>gNB2: N3 GTP-U (Src=10.5.0.40, Dst=10.5.0.101, TEID=0x00000001)
    gNB2-->>UE: ICMP Echo Reply (10.45.0.1 -> 10.45.0.12)
```

---

## 3. Wire-Level Dissection (`captures/5g_sa_mobility_handover.pcap`)

### 3.1 Dual gNodeB N2 Associations (`NGSetup`)

| Parameter | gNodeB 1 (`ueransim-gnb`) | gNodeB 2 (`ueransim-gnb2`) |
|---|---|---|
| **NGSetup Frames** | Frame `41` (Req) / Frame `43` (Resp) | Frame `435` (Req) / Frame `437` (Resp) |
| **N2 / N3 IPv4 Address** | `10.5.0.100` | `10.5.0.101` |
| **NR Cell Identity (NCI)** | `0x000000010` | `0x000000020` |
| **Tracking Area Code (TAC)**| `1` (PLMN `999-70`) | `1` (PLMN `999-70`) |
| **Supported Slice** | `SST: 1` | `SST: 1` |

### 3.2 N2 UE Context Release (`AN Release` — 3GPP TS 23.502 § 4.2.6)

* **Frame 486 (`NGAP UEContextReleaseRequest`)**:
  * **Source**: `10.5.0.100` (gNodeB 1) $\rightarrow$ `10.5.0.20` (AMF)
  * **Identifiers**: `AMF-UE-NGAP-ID = 11`, `RAN-UE-NGAP-ID = 1`
  * **Cause**: `RadioNetwork: unspecified (0)`
* **Frames 492 - 496 (`PFCP Session Modification Request / Response`)**:
  * **SMF (`10.5.0.30`) $\leftrightarrow$ UPF (`10.5.0.40`)**: Updates the Downlink FAR for both PDU sessions to drop the N3 tunnel binding towards `10.5.0.100` and transition to idle buffering.
* **Frames 505 & 506 (`UEContextReleaseCommand` / `UEContextReleaseComplete`)**:
  * AMF instructs gNodeB 1 to release the RRC context. The UE enters `CM-IDLE` while retaining its 5G-GUTI (`0xc000007a`) and allocated IPv4 addresses (`10.45.0.12` and `10.45.1.12`).

### 3.3 Cell Reselection & NAS `Service Request` via gNodeB 2 (3GPP TS 23.502 § 4.2.3.2)

* **Frame 582 (`NGAP InitialUEMessage` / `NAS Service Request`)**:
  * **Source**: **`10.5.0.101` (gNodeB 2)** $\rightarrow$ `10.5.0.20` (AMF)
  * **RRC Establishment Cause**: `mo-Data` (Mobile Originated Data on `uesimtun0`)
  * **User Location Information**: `NR-CGI: PLMN 999-70, NCI 0x000000020` (confirming cell reselection to gNodeB 2)
  * **5G-S-TMSI**: `AMF Set ID = 1, AMF Pointer = 0, 5G-TMSI = 0xc000007a`
  * **Uplink Data Status IE**: `PSI[1] = 1` (requesting user-plane reactivation for PDU Session 1)
* **Frames 590 & 591 (`InitialContextSetupRequest` / `InitialContextSetupResponse`)**:
  * AMF validates the UE's integrity MAC using $K_{\text{NASint}}$, derives a fresh $K_{\text{gNB}}$ for gNodeB 2, embeds `NAS Service Accept`, and establishes the N3 bearer on gNodeB 2 (`10.5.0.101`).
* **Frames 596 & 597 (`PFCP Session Modification Request / Response`)**:
  * SMF updates the UPF Downlink FAR `Outer Header Creation` IE to point to **`10.5.0.101` (gNodeB 2)** instead of `10.5.0.100` (gNodeB 1).

### 3.4 N3 GTP-U Path Switchover Verification (Before vs. After Mobility)

| Phase | Frames | Outer GTP-U Tunnel Endpoints | Uplink TEID | Downlink TEID | Inner UE IPv4 Flow |
|---|---|---|---|---|---|
| **Pre-Mobility (via gNB1)** | `414 - 419` | **`10.5.0.100`** $\leftrightarrow$ `10.5.0.40` | `0x0000f8a1` | `0x00000001` | **`10.45.0.12` $\leftrightarrow$ `10.45.0.1`** |
| **Post-Mobility (via gNB2)** | `608 - 656` | **`10.5.0.101`** $\leftrightarrow$ `10.5.0.40` | `0x0000f8a1` | `0x00000001` | **`10.45.0.12` $\leftrightarrow$ `10.45.0.1`** |

---

## 4. Wireshark Display Filters for Mobility Inspection

Open the mobility trace in Wireshark:

```bash
open -a Wireshark captures/5g_sa_mobility_handover.pcap
```

| Inspection Objective | Wireshark Display Filter |
|---|---|
| **All N2 NGAP Mobility Procedures** | `ngap` |
| **UE Context Release Sequence (AN Release)** | `ngap.procedureCode == 41 \|\| ngap.procedureCode == 42` |
| **NAS Service Request & Service Accept** | `nas_5gs.mm.message_type == 0x4c \|\| nas_5gs.mm.message_type == 0x4e` |
| **gNodeB 1 (`10.5.0.100`) GTP-U Traffic** | `gtp && ip.addr == 10.5.0.100` |
| **gNodeB 2 (`10.5.0.101`) GTP-U Traffic** | `gtp && ip.addr == 10.5.0.101` |
| **N4 PFCP Tunnel Modification Rules** | `pfcp.msg_type == 52 \|\| pfcp.msg_type == 53` |
