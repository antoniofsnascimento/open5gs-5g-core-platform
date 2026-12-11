# 5G Standalone (SA) Signaling Analysis and Protocol Dissection

---

## 1. Overview & Captured Scenario

This document provides an end-to-end technical dissection of 3GPP control-plane and user-plane signaling captured in the emulated 5G Standalone (SA) platform. 

The capture file (`captures/5g_sa_registration.pcap`, 2,667 frames, 12.8 s, recorded on 2026-11-19 at 14:42 UTC on the `5g_sa_net` bridge) documents the life cycle from gNodeB restart to authenticated subscriber attachment, session establishment, and encapsulated user-plane data forwarding. The annotated version with per-frame comments is `captures/5g_sa_registration_annotated.pcapng` (see Section 7).

The capture begins with the core network already in operation. Frames `905/907` (PFCP Session Modification) and `1382/1383` (PFCP Session Deletion) belong to the session of the preceding registration of the same UE, which the SMF releases when the UE registers again.

All values quoted below were extracted from the capture with `tshark` (Wireshark 4.6). Section 6.2 describes the Wireshark preference required to decode the NAS messages sent after the Security Mode Command.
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
| RRC (3GPP 38.331)   | SCTP (Port 38412) | TCP (h2c, no TLS here)| UDP (Port 8805)       |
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
    AMF->>gNB: NGAP DownlinkNASTransport [NAS: Authentication Request (RAND, AUTN, ngKSI=3)]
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
    gNB->>AMF: NGAP UplinkNASTransport [NAS: PDU Session Establishment Request] (same SCTP packet as Registration Complete, frame 1621)
    AMF->>SMF: Nsmf_PDUSession_CreateSMContext Request
    SMF->>UPF: N4 PFCP Session Establishment Request (PDR, FAR, QER; F-TEID CHOOSE)
    UPF-->>SMF: N4 PFCP Session Establishment Response (UPF N3 F-TEID 10.5.0.40 / 0x0000c17f)
    SMF-->>AMF: Nsmf_PDUSession_CreateSMContext Response (PDU Session Accept, UPF F-TEID)
    AMF->>gNB: NGAP PDUSessionResourceSetupRequest (UL tunnel: 10.5.0.40 / 0x0000c17f, PDU Session Accept)
    gNB->>UE: Radio Bearer Setup & NAS PDU Session Establishment Accept (IP=10.45.0.5)
    gNB-->>AMF: NGAP PDUSessionResourceSetupResponse (DL tunnel: 10.5.0.100 / 0x00000001)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext Request (gNB DL F-TEID)
    SMF->>UPF: N4 PFCP Session Modification Request (FAR outer header 10.5.0.100 / 0x00000001)
    UPF-->>SMF: N4 PFCP Session Modification Response

    Note over UE,UPF: Phase E: User-Plane Data Forwarding (N3 Tunnel)
    UE->>gNB: ICMP Echo Request (Inner: 10.45.0.5 -> 10.45.0.1)
    gNB->>UPF: GTP-U Tunnel (TEID=0x0000c17f, allocated by UPF, Inner: 10.45.0.5 -> 10.45.0.1)
    UPF-->>gNB: GTP-U Tunnel (TEID=0x00000001, allocated by gNB, Inner: 10.45.0.1 -> 10.45.0.5)
    gNB-->>UE: ICMP Echo Reply (Inner: 10.45.0.1 -> 10.45.0.5)
```

---

## 4. Detailed Procedure Dissection

### 4.1 NG Setup Procedure (3GPP TS 38.413 § 8.7.1)

* **Frame 919 (`NGSetupRequest`)**:
  * **Source**: `10.5.0.100` (gNodeB)
  * **Destination**: `10.5.0.20` (AMF), SCTP Port 38412, Payload Protocol ID: 60 (`NGAP`)
  * **Key Information Elements**:
    * `GlobalRANNodeID`: gNodeB ID `0x00000001` (bit length 32). With `idLength: 32`, the gNB ID is the 32 most significant bits of the 36-bit NCI `0x000000010`; the remaining 4 bits (`0x0`) are the local cell ID.
    * `SupportedTAList`: TAC = 1, Broadcast PLMN = `999-70`
    * `SliceSupportList`: S-NSSAI SST = 1 (eMBB), SD = Not configured
    * `DefaultPagingDRX`: v128
* **Frame 921 (`NGSetupResponse`)**:
  * **Source**: `10.5.0.20` (AMF)
  * **Destination**: `10.5.0.100` (gNodeB)
  * **Key Information Elements**:
    * `AMFName`: `open5gs-amf0`
    * `ServedGUAMIList`: PLMN = `999-70`, AMF Region ID = 2, AMF Set ID = 1, AMF Pointer = 0
    * `RelativeAMFCapacity`: 255
    * `PLMNSupportList`: PLMN `999-70`, S-NSSAI `SST=1`

### 4.2 Initial UE Registration & 5G-AKA Authentication (3GPP TS 24.501, TS 33.501)

* **Frame 1336 (`InitialUEMessage` / `Registration Request`)**:
  * **Procedure**: Initial UE NAS message encapsulated over NGAP.
  * **Key Information Elements**:
    * `RAN-UE-NGAP-ID`: 1 (Assigned by gNodeB for radio context tracking)
    * `UserLocationInformationNR`: TAI = `999-70 / 1`, NCGI = `999-70 / 0x000000010`
    * `RRCEstablishmentCause`: `mo-Signalling` (Mobile Originated Signalling)
    * `5GS Registration Type`: `Initial registration`
    * `5GS Mobile Identity`: SUCI with **Protection Scheme ID 0 (null scheme)**, Home Network Public Key ID 0, MSIN `0000000001`. With the null scheme the MSIN travels in clear, so this SUCI does not conceal the subscriber identity (see `docs/security-audit.md`, Section 5).
    * `UE Security Capabilities`: 5G-EA0..EA3 and 5G-IA0..IA3 supported (EEA/EIA0..3 also advertised)
* **Frame 1480 (`DownlinkNASTransport` / `Authentication Request`)**:
  * **Key Information Elements**:
    * `AMF-UE-NGAP-ID`: 4 (Assigned by AMF)
    * `ngKSI`: 3 (NAS Key Set Identifier)
    * `ABBA`: `0x0000`
    * `RAND`: `604011444eff4b5dff3b8204af951d60`
    * `AUTN`: `4f8cc04257d78000c6c535e8b2f24458` ($SQN \oplus AK \parallel AMF \parallel MAC$)
* **Frame 1483 (`UplinkNASTransport` / `Authentication Response`)**:
  * **Key Information Elements**:
    * `Authentication Response Parameter (RES*)`: Computed by the UE using Milenage with root key $K$ and $OP_c$.
    * Validated by AUSF via SBI (`Nausf_UEAuthentication_Authenticate`, frames 1485 / 1504).

### 4.3 NAS Security Mode Control & Context Setup (3GPP TS 33.501 § 6.7.2)

* **Frame 1506 (`Security Mode Command`)**:
  * **Security header type**: 3 (integrity protected with new 5GS security context), NAS-MAC `0x9e8ddfbd`, sequence number 0.
  * **Ciphering Algorithm Selected**: `5G-EA0` (null ciphering). The AMF selects EA0 because `ciphering_order` in `config/open5gs/amf.yaml` lists `NEA0` first, although the UE supports EA1..EA3. This laboratory configuration ([ADR-005](adr/0005-laboratory-security-configuration.md)) preserves the readability of NAS at the cost of NAS confidentiality.
  * **Integrity Algorithm Selected**: `128-5G-IA2` (AES-CMAC).
  * **Replayed UE Security Capabilities**: Sent to prevent bidding-down attacks.
* **Frame 1509 (`Security Mode Complete`)**:
  * **Security header type**: 4 (integrity protected and ciphered with new 5GS security context), NAS-MAC `0xc21ea176`.
  * Carries the UE IMEISV `4370816125816151` (the `imeiSv` value in `config/ueransim/open5gs-ue.yaml`).
* **Frame 1612 (`InitialContextSetupRequest`)**:
  * **SecurityKey**: $K_{\text{gNB}}$ derived from $K_{\text{AMF}}$ for AS (Access Stratum) protection.
  * **Allowed NSSAI**: S-NSSAI `SST=1`.
  * **NAS-PDU**: `Registration Accept`, allocating a 5G-GUTI with 5G-TMSI `0xc0000725`.
* **Frame 1613 (`InitialContextSetupResponse`)**: gNodeB confirms the UE context.
* **Frame 1621 (two `UplinkNASTransport` messages in one SCTP packet)**: `Registration Complete` and `UL NAS Transport` carrying `PDU Session Establishment Request` (DNN `internet`).

### 4.4 PDU Session Establishment & PFCP Session Control (3GPP TS 23.502 § 4.3.2)

* **Frame 1625 (SBI, AMF -> SMF)**: `Nsmf_PDUSession_CreateSMContext` carrying the N1 `PDU Session Establishment Request`.
* **Frame 1663 (`PFCP Session Establishment Request`)**:
  * **Source**: `10.5.0.30` (SMF)
  * **Destination**: `10.5.0.40` (UPF), UDP Port 8805
  * **Node ID**: `10.5.0.30`
  * **CP F-SEID**: Assigned by SMF
  * **Create PDR**: PDR 1 (source interface Core, UE IP `10.45.0.5`, downlink), PDR 2 and PDR 4 (source interface Access, F-TEID with `CHOOSE`, i.e. the UPF allocates the N3 TEID), PDR 3 (source interface CP-function).
  * **Create FAR**: forwarding rules for each direction; the downlink FAR has no gNodeB tunnel yet.
* **Frame 1664 (`PFCP Session Establishment Response`)**:
  * **Created PDR 2 / 4**: UPF N3 F-TEID `10.5.0.40`, TEID `0x0000c17f`.
  * **Created PDR 3**: F-TEID `10.5.0.40`, TEID `0x00004477` (CP-function PDR).
* **Frame 1682 (SBI, SMF -> AMF)**: `PDU Session Establishment Accept` and `PDUSessionResourceSetupRequestTransfer`.
* **Frame 1685 (`PDUSessionResourceSetupRequest`)**:
  * **AMF -> gNodeB**: Requests resources for PDU Session ID 1 and carries the NAS `PDU Session Establishment Accept`.
  * **UL GTP-U tunnel (UPF side)**: `10.5.0.40`, TEID `0x0000c17f`.
  * **QoS Flow Setup Request**: QFI = 1, 5QI = 9 (default non-GBR internet access).
* **Frame 1689 (`PDUSessionResourceSetupResponse`)**:
  * **gNodeB -> AMF**: Acknowledges resource setup.
  * **DL GTP-U tunnel (gNodeB side)**: `10.5.0.100`, TEID `0x00000001`.
* **Frame 1694 (`PFCP Session Modification Request`)**:
  * SMF updates the downlink FAR with the gNodeB tunnel (`10.5.0.100`, TEID `0x00000001`), completing the bidirectional N3 path.

### 4.5 User-Plane N3 GTP-U Traffic (3GPP TS 29.281)

* **Frames 1720 - 2439 (5 ICMP Echo Request / Reply pairs over GTP-U)**:
  * **Uplink (Frame 1720)**:
    * Outer IP: `10.5.0.100:2152` -> `10.5.0.40:2152` (UDP)
    * GTP-U Header: TEID `0x0000c17f` (allocated by the UPF), PDU Session Container with QFI 1
    * Inner IP: `10.45.0.5` (UE `uesimtun0`) -> `10.45.0.1` (UPF `ogstun`)
    * Payload: ICMP Echo Request (seq=1)
  * **Downlink (Frame 1721)**:
    * Outer IP: `10.5.0.40:2152` -> `10.5.0.100:2152` (UDP)
    * GTP-U Header: TEID `0x00000001` (allocated by the gNodeB)
    * Inner IP: `10.45.0.1` -> `10.45.0.5`
    * Payload: ICMP Echo Reply (seq=1)

---

## 5. Summary of 3GPP Information Elements (IEs)

| Parameter / IE | Extracted Value | Frame | 3GPP Reference | Architectural Role |
|---|---|---|---|---|
| **PLMN ID** | MCC: `999`, MNC: `70` | 919 | 3GPP TS 23.003 | Test network PLMN identity |
| **TAC** | `1` | 919 | 3GPP TS 23.003 | Tracking Area Code for paging & mobility |
| **gNodeB ID** | `0x00000001` (len=32) | 919 | 3GPP TS 38.413 § 9.3.1.6 | Unique base station identifier |
| **NR Cell Identity** | `0x000000010` | 1336 | 3GPP TS 38.413 § 9.3.1.7 | gNB ID + local cell ID |
| **SUCI** | null scheme, MSIN `0000000001` | 1336 | 3GPP TS 33.501 § 6.12.2 | Subscription identifier (not concealed with null scheme) |
| **SUPI** | `imsi-999700000000001` | SBI | 3GPP TS 23.501 § 5.9.2 | Subscription Permanent Identifier |
| **ngKSI** | `3` | 1480 | 3GPP TS 24.501 § 9.11.3.32 | NAS key set identifier |
| **S-NSSAI** | SST: `1` (eMBB), SD: None | 1612 | 3GPP TS 23.501 § 5.15 | Single Network Slice Selection Assistance Info |
| **DNN** | `internet` | 1621 | 3GPP TS 23.501 § 5.6 | Data Network Name (equivalent to 4G APN) |
| **5QI** | `9` (Non-GBR) | 1685 | 3GPP TS 23.501 § 5.7.4 | 5G QoS Identifier (default QoS flow) |
| **NAS Integrity** | `128-5G-IA2` (AES-CMAC) | 1506 | 3GPP TS 33.501 § 5.11.1 | Integrity protection for NAS |
| **NAS Ciphering** | `5G-EA0` (Null) | 1506 | 3GPP TS 33.501 § 5.11.1 | No NAS confidentiality |
| **5G-TMSI** | `0xc0000725` | 1612 | 3GPP TS 23.003 § 2.10 | Temporary identity in the 5G-GUTI |
| **UE IPv4** | `10.45.0.5` (pool `10.45.0.0/24`) | 1663 | 3GPP TS 23.501 § 5.8.2.2 | Allocated PDU Session address |
| **UPF N3 TEID** | `0x0000c17f` | 1664 / 1685 | 3GPP TS 29.281 | Uplink tunnel, allocated by the UPF |
| **gNB N3 TEID** | `0x00000001` | 1689 / 1694 | 3GPP TS 29.281 | Downlink tunnel, allocated by the gNodeB |

---

## 6. Wireshark Visual Inspection Guide (macOS)

Open the annotated capture (frame comments are shown in the packet details pane and can be listed with the `frame.comment` filter):

```bash
open -a Wireshark captures/5g_sa_registration_annotated.pcapng
```

### 6.1 Recommended Display Filters

| Filter Purpose | Wireshark Display Filter | Description |
|---|---|---|
| **Annotated frames only** | `frame.comment` | The frames commented in the annotated pcapng |
| **All Control-Plane (NGAP)** | `ngap` | Displays all N2 messages between gNodeB and AMF |
| **NAS Mobility Management** | `nas_5gs.mm` | Registration, Authentication, Security Mode |
| **NAS Session Management** | `nas_5gs.sm` | PDU Session Establishment Request / Accept (requires 6.2) |
| **Registration Request / Accept / Complete** | `nas_5gs.mm.message_type in {0x41, 0x42, 0x43}` | Accept and Complete require 6.2 |
| **PDU Session Establishment Request / Accept** | `nas_5gs.sm.message_type in {0xc1, 0xc2}` | Requires 6.2 |
| **N4 User-Plane Control** | `pfcp` | SMF <-> UPF PFCP Heartbeats and Session Rules |
| **N3 User-Plane Tunnel** | `gtp` | All GTP-U tunneled user packets |
| **Inner User Traffic** | `icmp` or `ip.addr == 10.45.0.5` | Decapsulated payload inside GTP-U |
| **SBI Core Microservices** | `http2` | HTTP/2 REST transactions across 5GC |
| **Complete Control Flow** | `ngap || pfcp || sctp.port == 38412 || udp.port == 8805` | Unified 5G control-plane view |

### 6.2 Decoding NAS Messages Sent After the Security Mode Command

After frame 1506 every NAS message carries security header type 2 or 4 ("integrity protected and ciphered"). Since the negotiated algorithm is `5G-EA0`, the payload is in plain text; Wireshark, however, does not assume null ciphering by default and displays only `Encrypted data`. As a result, `Registration Accept` (frame 1612), `Registration Complete` and `PDU Session Establishment Request` (frame 1621), and `PDU Session Establishment Accept` (frame 1685) are **not visible** with the default settings.

Enable **Preferences -> Protocols -> NAS-5GS -> "Try to detect and decode 5G-EA0 ciphered messages"** (preference `nas-5gs.null_decipher`). From the command line:

```bash
tshark -o nas-5gs.null_decipher:TRUE -r captures/5g_sa_registration.pcap \
  -Y 'nas_5gs.mm.message_type in {0x41, 0x42, 0x43} || nas_5gs.sm.message_type in {0xc1, 0xc2}'
```

Expected output: frames 1336 (Registration Request), 1509 (Security Mode Complete, whose NAS Message Container repeats the full Registration Request), 1612 (Registration Accept), 1621 (Registration Complete + PDU Session Establishment Request), 1625 and 1682 (the same 5GSM messages inside SBI), and 1685 (PDU Session Establishment Accept).

Other preferences worth checking:
1. **Preferences -> Protocols -> SCTP**: *Dissect payload protocols* enabled.
2. **Preferences -> Protocols -> GTP**: UDP port `2152` registered.
3. **Preferences -> Protocols -> HTTP2**: TCP port `7777` decoded as HTTP/2 (Cleartext).

---

## 7. Annotated Capture & Automated CLI Dissection

### 7.1 Annotated pcapng

The classic `.pcap` format cannot store comments, so the annotated deliverable is a separate pcapng file generated from the raw capture:

```bash
./scripts/annotate_capture.sh
# -> captures/5g_sa_registration_annotated.pcapng
```

The script uses `editcap -a <frame>:<comment>` (local Wireshark installation or the `nicolaka/netshoot` container) and leaves the original `.pcap` unchanged. The comments explain each key frame: NG Setup, Registration Request with null-scheme SUCI, the SBI 5G-AKA exchange (including the cleartext `K`/`OPc` in frame 1472), Authentication, Security Mode, Registration Accept, PDU Session Establishment, PFCP tunnel setup, and the first GTP-U packets.

### 7.2 CLI Dissection Tool

To analyze the capture without opening the Wireshark GUI:

```bash
./scripts/analyze_signaling.sh [captures/5g_sa_registration.pcap]
```

This script:
1. Runs `tshark` inside the `nicolaka/netshoot` container (no local Wireshark required), with `nas-5gs.null_decipher` enabled.
2. Formats tabular summaries of N2/NGAP, N1/NAS-5GS, N4/PFCP, and N3/GTP-U flows.
3. Checks the presence of 13 procedures and exits with an error if any is missing, including `Registration Accept` and `PDU Session Establishment Accept`.
