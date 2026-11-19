# 5G Standalone (SA) Signaling Analysis and Protocol Dissection

---

## 1. Overview & Captured Scenario

This document provides an end-to-end technical dissection of 3GPP control-plane and user-plane signaling captured in the emulated 5G Standalone (SA) platform. 

The capture file (`captures/5g_sa_registration.pcap`) documents the full life cycle from cold radio link setup to authenticated subscriber attachment, session establishment, and encapsulated user-plane data forwarding:
1. **NG Setup**: Transport association and capability exchange between gNodeB and AMF over SCTP.
2. **5GS Initial Registration**: Primary identity transmission, SUCI/SUPI handling, and 5G-AKA authentication vector retrieval.
3. **5G-AKA Mutual Authentication**: Network verification and UE cryptographic verification using the Milenage algorithm.
4. **NAS Security Mode Control**: Negotiation of integrity protection (`128-5G-IA2`) and ciphering algorithms (`5G-EA0`).
5. **Initial Context Setup**: Radio bearer configuration, security key derivation ($K_{\text{gNB}}$), and Registration Accept delivery.
6. **PDU Session Establishment**: SMF selection, PFCP session initialization on UPF, GTP-U tunnel allocation, and IP address assignment.
7. **User-Plane Encapsulation (N3 GTP-U)**: Bidirectional ICMP echo request and reply flows tunneled across the virtual radio interface.

---

## 2. 5G SA Protocol Architecture

```
+-----------------------------------------------------------------------------------------+
|                               CONTROL PLANE (C-PLANE)                                   |
+---------------------+-------------------+-----------------------+-----------------------+
|  UE <-> gNodeB (Uu) | gNodeB <-> AMF(N2)| AMF <-> AUSF/UDM/SMF  | SMF <-> UPF (N4)      |
+---------------------+-------------------+-----------------------+-----------------------+
| 5GMM / 5GSM (N1)    | NGAP (3GPP 38.413)| SBI (HTTP/2 + JSON)   | PFCP (3GPP 29.244)    |
| RRC (3GPP 38.331)   | SCTP (Port 38412) | TCP / TLS             | UDP (Port 8805)       |
| PDCP / RLC / MAC / PHY| IP (10.5.0.0/16)| IP (10.5.0.0/16)      | IP (10.5.0.0/16)      |
+---------------------+-------------------+-----------------------+-----------------------+

+-----------------------------------------------------------------------------------------+
|                                USER PLANE (U-PLANE)                                     |
+---------------------+-------------------------------------------+-----------------------+
|  UE <-> gNodeB (Uu) |             gNodeB <-> UPF (N3)           |       UPF <-> DN (N6) |
+---------------------+-------------------------------------------+-----------------------+
| User IP (10.45.0.5) | GTP-U (3GPP 29.281, UDP Port 2152)        | User IP (10.45.0.5)   |
| PDCP / RLC / MAC / PHY| Outer Transport IP (10.5.0.100 <-> 10.5.0.40)| Ethernet / IP Routing|
+---------------------+-------------------------------------------+-----------------------+
```

---

## 3. End-to-End Signaling Sequence Flow

The following sequence details all intercepted messages across the N1, N2, N4, and SBI interfaces:

```mermaid
sequenceDiagram
    autonumber
    participant UE as UERANSIM UE
    participant gNB as UERANSIM gNB
    participant AMF as Open5GS AMF
    participant AUSF as Open5GS AUSF
    participant UDM as Open5GS UDM
    participant SMF as Open5GS SMF
    participant UPF as Open5GS UPF

    Note over gNB,AMF: Phase A: NGAP Transport Setup (N2)
    gNB->>AMF: NGSetupRequest (gNB ID, TAC=1, PLMN=999-70, S-NSSAI=1)
    AMF-->>gNB: NGSetupResponse (AMF Name=open5gs-amf0, Served GUAMI List)

    Note over UE,AMF: Phase B: Registration & 5G-AKA Authentication
    UE->>gNB: RRC Setup & NAS Registration Request (SUCI, 5GS-Update-Type)
    gNB->>AMF: NGAP InitialUEMessage [NAS: Registration Request]
    AMF->>AUSF: Nausf_UEAuthentication_Authenticate Request (SUCI, ServingNetworkName)
    AUSF->>UDM: Nudm_UEAuthentication_Get Request (SUPI/SUCI)
    UDM-->>AUSF: 5G-AKA Authentication Vectors (RAND, AUTN, HXRES*, Kausf)
    AUSF-->>AMF: Authentication Response (RAND, AUTN, HXRES*)
    AMF->>gNB: NGAP DownlinkNASTransport [NAS: Authentication Request (RAND, AUTN, ngKSI=1)]
    gNB->>UE: NAS Authentication Request
    UE->>UE: Verify AUTN (Milenage SQN ⊕ AK), Calculate RES* and Kseaf
    UE->>gNB: NAS Authentication Response (RES*)
    gNB->>AMF: NGAP UplinkNASTransport [NAS: Authentication Response (RES*)]
    AMF->>AUSF: Nausf_UEAuthentication Confirmation (RES*)
    AUSF-->>AMF: Authentication Successful (Kseaf)

    Note over UE,AMF: Phase C: Security Mode Control & Context Setup
    AMF->>gNB: NGAP DownlinkNASTransport [NAS: Security Mode Command (5G-IA2, 5G-EA0)]
    gNB->>UE: NAS Security Mode Command
    UE->>gNB: NAS Security Mode Complete (IMEISV, Replayed Capabilities)
    gNB->>AMF: NGAP UplinkNASTransport [NAS: Security Mode Complete]
    AMF->>gNB: NGAP InitialContextSetupRequest (KgNB, Allowed-NSSAI, Registration Accept)
    gNB-->>AMF: NGAP InitialContextSetupResponse
    UE->>gNB: NAS Registration Complete
    gNB->>AMF: NGAP UplinkNASTransport [NAS: Registration Complete]

    Note over UE,UPF: Phase D: PDU Session Establishment & User-Plane
    UE->>gNB: NAS PDU Session Establishment Request (DNN=internet, S-NSSAI=1)
    gNB->>AMF: NGAP UplinkNASTransport [NAS: PDU Session Establishment Request]
    AMF->>SMF: Nsmf_PDUSession_CreateSMContext Request
    SMF->>UPF: N4 PFCP Session Establishment Request (PDR, FAR, QER)
    UPF-->>SMF: N4 PFCP Session Establishment Response (UPF DL F-TEID)
    SMF-->>AMF: Nsmf_PDUSession_CreateSMContext Response (PDU Session Accept, UPF F-TEID)
    AMF->>gNB: NGAP PDUSessionResourceSetupRequest (GTP-U UL TEID, PDU Session Accept)
    gNB->>UE: Radio Bearer Setup & NAS PDU Session Establishment Accept (IP=10.45.0.5)
    gNB-->>AMF: NGAP PDUSessionResourceSetupResponse (gNB DL F-TEID)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext Request (gNB DL F-TEID)
    SMF->>UPF: N4 PFCP Session Modification Request (Bind gNB DL F-TEID)
    UPF-->>SMF: N4 PFCP Session Modification Response

    Note over UE,UPF: Phase E: User-Plane Data Forwarding (N3 Tunnel)
    UE->>gNB: ICMP Echo Request (Inner: 10.45.0.5 -> 10.45.0.1)
    gNB->>UPF: GTP-U Tunnel (TEID=0x0000c17f, Inner: 10.45.0.5 -> 10.45.0.1)
    UPF-->>gNB: GTP-U Tunnel (TEID=0x00000001, Inner: 10.45.0.1 -> 10.45.0.5)
    gNB-->>UE: ICMP Echo Reply (Inner: 10.45.0.1 -> 10.45.0.5)
```

---

## 4. Detailed Procedure Dissection

### 4.1 NG Setup Procedure (3GPP TS 38.413 § 8.7.3)

* **Frame 919 (`NGSetupRequest`)**:
  * **Source**: `10.5.0.100` (gNodeB)
  * **Destination**: `10.5.0.20` (AMF), SCTP Port 38412, Payload Protocol ID: 60 (`NGAP`)
  * **Key Information Elements**:
    * `GlobalRANNodeID`: gNodeB ID `0x00000010` (Bit length: 32)
    * `SupportedTAList`: TAC = 1, Broadcast PLMN = `999-70`
    * `SliceSupportList`: S-NSSAI SST = 1 (eMBB), SD = Not configured
    * `DefaultPagingDRX`: v128
* **Frame 921 (`NGSetupResponse`)**:
  * **Source**: `10.5.0.20` (AMF)
  * **Destination**: `10.5.0.100` (gNodeB)
  * **Key Information Elements**:
    * `AMFName`: `open5gs-amf0`
    * `ServedGUAMIList`: PLMN = `999-70`, AMF Region ID = 2, AMF Set ID = 1, AMF Pointer = 0
    * `RelativeAMFCapacity`: 100
    * `PLMNSupportList`: PLMN `999-70`, S-NSSAI `SST=1`

### 4.2 Initial UE Registration & 5G-AKA Authentication (3GPP TS 24.501, TS 33.501)

* **Frame 1336 (`InitialUEMessage` / `Registration Request`)**:
  * **Procedure**: Initial UE NAS message encapsulated over NGAP.
  * **Key Information Elements**:
    * `RAN-UE-NGAP-ID`: 1 (Assigned by gNodeB for radio context tracking)
    * `UserLocationInformationNR`: TAI = `999-70 / 1`, NCGI = `999-70 / 0x000000010`
    * `RRCEstablishmentCause`: `mo-Signalling` (Mobile Originated Signalling)
    * `5GS Registration Type`: `Initial registration`
    * `5GS Mobile Identity`: SUCI (`suci-0-999-70-0000-0-0-0000000001`, Profile A/B unencrypted null-scheme)
    * `UE Security Capabilities`: 5G-EA0..EA3 supported, 5G-IA0..IA3 supported
* **Frame 1480 (`DownlinkNASTransport` / `Authentication Request`)**:
  * **Key Information Elements**:
    * `AMF-UE-NGAP-ID`: 1 (Assigned by AMF)
    * `ngKSI`: 1 (NAS Key Set Identifier)
    * `RAND`: 128-bit random challenge generated by UDM/AUSF
    * `AUTN`: 128-bit authentication token ($SQN \oplus AK \parallel AMF \parallel MAC$)
* **Frame 1483 (`UplinkNASTransport` / `Authentication Response`)**:
  * **Key Information Elements**:
    * `Authentication Response Parameter (RES*)`: Computed by the UE SIM using Milenage with root key $K$ and $OP_c$.
    * Validated by AUSF via SBI (`Nausf_UEAuthentication_Authenticate`).

### 4.3 NAS Security Mode Control & Context Setup (3GPP TS 33.501 § 6.7.2)

* **Frame 1506 (`Security Mode Command`)**:
  * **Ciphering Algorithm Selected**: `5G-EA0` (Null ciphering, allowing full visibility for development analysis).
  * **Integrity Algorithm Selected**: `128-5G-IA2` (128-bit AES integrity protection).
  * **Replayed UE Security Capabilities**: Sent to prevent bidding-down attacks.
* **Frame 1509 (`Security Mode Complete`)**:
  * Transmitted by UE with valid Message Authentication Code (MAC) verifying integrity key $K_{\text{NASint}}$.
  * Carries UE IMEISV (`8600000000000100`).
* **Frame 1612 (`InitialContextSetupRequest`)**:
  * **SecurityKey**: $K_{\text{gNB}}$ derived from $K_{\text{AMF}}$ for AS (Access Stratum) encryption and integrity.
  * **Allowed NSSAI**: S-NSSAI `SST=1`.
  * **NAS-PDU**: `Registration Accept` containing allocated 5G-GUTI.

### 4.4 PDU Session Establishment & PFCP Session Control (3GPP TS 23.502 § 4.3.2)

* **Frame 1663 (`PFCP Session Establishment Request`)**:
  * **Source**: `10.5.0.30` (SMF)
  * **Destination**: `10.5.0.40` (UPF), UDP Port 8805
  * **Node ID**: `10.5.0.30`
  * **CP F-SEID**: Assigned by SMF
  * **Create PDR (Packet Detection Rule)**: Match incoming N3 GTP-U packets.
  * **Create FAR (Forwarding Action Rule)**: Action = FORW (Forward to DN).
* **Frame 1664 (`PFCP Session Establishment Response`)**:
  * **UPF F-SEID**: Session endpoint allocated by UPF.
  * **Local F-TEID**: UPF N3 Endpoint `10.5.0.40`, TEID = `0x00000001`.
* **Frame 1685 (`PDUSessionResourceSetupRequest`)**:
  * **AMF -> gNodeB**: Requests radio data bearer for PDU Session ID 1.
  * **UL GTP-U Address**: `10.5.0.40`, TEID `0x00000001`.
  * **QoS Flow Setup Request**: QFI = 1, 5QI = 9 (Default non-GBR internet access).
* **Frame 1689 (`PDUSessionResourceSetupResponse`)**:
  * **gNodeB -> AMF**: Acknowledges resource reservation.
  * **DL GTP-U Address**: `10.5.0.100`, TEID = `0x0000c17f`.
* **Frame 1694 (`PFCP Session Modification Request`)**:
  * SMF provides UPF with gNodeB's DL TEID (`0x0000c17f`) to complete the bidirectional N3 data path.

### 4.5 User-Plane N3 GTP-U Traffic (3GPP TS 29.281)

* **Frames 1720 - 2439 (ICMP Echo Request & Reply over GTP-U)**:
  * **Uplink (Frame 1720)**:
    * Outer IP: `10.5.0.100:2152` -> `10.5.0.40:2152` (UDP)
    * GTP-U Header: TEID `0x0000c17f`, Flags = `0x30` (v1, Protocol Type=GTP)
    * Inner IP: `10.45.0.5` (UE `uesimtun0`) -> `10.45.0.1` (UPF Gateway)
    * Payload: ICMP Echo Request (seq=1)
  * **Downlink (Frame 1721)**:
    * Outer IP: `10.5.0.40:2152` -> `10.5.0.100:2152` (UDP)
    * GTP-U Header: TEID `0x00000001`
    * Inner IP: `10.45.0.1` -> `10.45.0.5`
    * Payload: ICMP Echo Reply (seq=1)

---

## 5. Summary of 3GPP Information Elements (IEs)

| Parameter / IE | Extracted Value | 3GPP Protocol & Reference | Architectural Role |
|---|---|---|---|
| **PLMN ID** | MCC: `999`, MNC: `70` | 3GPP TS 23.003 | Test network PLMN identity |
| **TAC** | `1` | 3GPP TS 23.003 | Tracking Area Code for paging & mobility |
| **gNodeB ID** | `0x00000010` (len=32) | 3GPP TS 38.413 § 9.3.1.6 | Unique base station identifier |
| **SUCI** | `suci-0-999-70-0000-0-0-0000000001` | 3GPP TS 33.501 § 6.1.2 | Subscription Concealed Identifier |
| **SUPI** | `imsi-999700000000001` | 3GPP TS 23.501 § 5.9.2 | Subscription Permanent Identifier |
| **S-NSSAI** | SST: `1` (eMBB), SD: None | 3GPP TS 23.501 § 5.15 | Single Network Slice Selection Assistance Info |
| **DNN** | `internet` | 3GPP TS 23.501 § 5.6 | Data Network Name (equivalent to 4G APN) |
| **5QI** | `9` (Non-GBR) | 3GPP TS 23.501 § 5.7 | 5G QoS Identifier (Default Internet) |
| **NAS Integrity** | `128-5G-IA2` (AES-CMAC) | 3GPP TS 33.501 § 5.1.1 | Cryptographic protection for NAS frames |
| **NAS Ciphering** | `5G-EA0` (Null) | 3GPP TS 33.501 § 5.1.1 | Ciphering profile (visible payload) |
| **UE IPv4** | `10.45.0.5/16` | 3GPP TS 29.502 | Allocated PDU Session address |
| **UPF N3 TEID** | `0x00000001` | 3GPP TS 29.281 | Downlink GTP-U tunnel identifier |
| **gNB N3 TEID** | `0x0000c17f` | 3GPP TS 29.281 | Uplink GTP-U tunnel identifier |

---

## 6. Wireshark Visual Inspection Guide (macOS)

The captured `.pcap` file can be analyzed directly on macOS using Wireshark:

```bash
open -a Wireshark captures/5g_sa_registration.pcap
```

### 6.1 Recommended Display Filters

| Filter Purpose | Wireshark Display Filter | Description |
|---|---|---|
| **All Control-Plane (NGAP)** | `ngap` | Displays all N2 messages between gNodeB and AMF |
| **NAS Mobility Management** | `nas-5gs.mm` | Displays Registration, Authentication, Security Mode |
| **NAS Session Management** | `nas-5gs.sm` | Displays PDU Session Establishment requests/accepts |
| **N4 User-Plane Control** | `pfcp` | Displays SMF <-> UPF PFCP Heartbeats and Session Rules |
| **N3 User-Plane Tunnel** | `gtp` | Displays all GTP-U tunneled user packets |
| **Inner User Traffic** | `icmp` or `ip.addr == 10.45.0.5` | Filters decapsulated payload inside GTP-U |
| **SBI Core Microservices** | `http2` | Displays HTTP/2 REST transactions across 5GC |
| **Complete Control Flow** | `ngap || pfcp || sctp.port == 38412 || udp.port == 8805` | Unified 5G control-plane view |

### 6.2 Enabling Wireshark Protocol Decoders

To ensure all dissectors unpack the frames correctly:
1. Go to **Preferences -> Protocols -> SCTP**: Ensure *Dissect payload protocols* is enabled.
2. Go to **Preferences -> Protocols -> GTP**: Ensure UDP port `2152` is registered.
3. Go to **Preferences -> Protocols -> HTTP2**: Ensure TCP port `7777` is registered as HTTP/2 (Cleartext).

---

## 7. Automated CLI Dissection Tool

To analyze the capture without opening Wireshark GUI, run the automated analysis script:

```bash
./scripts/analyze_signaling.sh [captures/5g_sa_registration.pcap]
```

This script:
1. Runs a containerized `tshark` engine (`nicolaka/netshoot`) matching the exact Linux kernel dissectors.
2. Formats tabular summaries of N2/NGAP, N1/NAS-5GS, N4/PFCP, and N3/GTP-U flows.
3. Automatically validates 10 individual 3GPP conformance checkpoints.
