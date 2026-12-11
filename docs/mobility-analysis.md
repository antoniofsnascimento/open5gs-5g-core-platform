# 5G Standalone (SA) Multi-gNodeB Idle-Mode Mobility & N3 Path Switchover

---

## 0. Scope

The reference scenario for mobility is an **intra-AMF handover** between two gNodeBs (Xn-based handover with `PathSwitchRequest`, or N2-based handover with `HandoverRequired` / `HandoverRequest` / `HandoverNotify`, 3GPP TS 23.502 § 4.9.1). **UERANSIM v3.2.6 does not implement any handover procedure**, and that scenario cannot be executed with this toolchain:

* The official feature list (UERANSIM wiki, *Feature Set*, https://github.com/aligungr/UERANSIM/wiki/Feature-Set) enumerates the implemented NGAP procedures (NG Setup, Initial UE Message, Initial Context Setup, PDU Session Resource Setup/Release, UE Context Release/Modification, Paging, NAS transport, ...). No handover or path switch procedure is listed.
* The v3.2.6 release notes (https://github.com/aligungr/UERANSIM/wiki/Release-Notes) do not mention handover.
* In issue #634 (https://github.com/aligungr/UERANSIM/issues/634, May 2023) the maintainer states that the project is no longer actively developed and that the handover feature was cancelled.
* The gNodeB `nr-cli` exposes only `info`, `status`, `amf-list`, `amf-info`, `ue-list`, `ue-count` (wiki *Usage* page) plus `ue-release`; there is no command to trigger a handover.

The platform therefore evaluates the closest procedure supported by UERANSIM, **idle-mode mobility** ([ADR-003](adr/0003-idle-mode-mobility-instead-of-handover.md)). The UE is moved to `CM-IDLE` on gNodeB 1, gNodeB 1 is stopped so that the only cell left is gNodeB 2, and the UE reconnects through gNodeB 2 with a NAS `Service Request`. The AMF, SMF, UPF, PDU session and UE IP address stay the same, and the SMF moves the N3 downlink tunnel to the new gNodeB.

The two procedures differ as follows:

| Aspect | Intra-AMF handover | Idle-mode mobility (evaluated) |
|---|---|---|
| UE state during the move | `CM-CONNECTED` | `CM-IDLE` |
| Trigger | Measurement reports / RAN decision | Cell disappears (gNB1 container stopped) |
| N2 messages | `HandoverRequired`, `HandoverRequest`, `HandoverCommand`, `HandoverNotify` (N2) or `PathSwitchRequest` (Xn) | `UEContextRelease*`, then `InitialUEMessage [Service Request]` and `InitialContextSetup` on the new gNB |
| User-plane interruption | Minimal (data forwarding between gNBs) | Downlink buffered in the UPF until the Service Request completes |
| Present in the capture | No (no handover or path switch messages) | Yes |

The corresponding capture is `captures/5g_sa_idle_mobility.pcap`.

---

## 1. 3GPP 5G Mobility & Connection Management Architecture

In 3GPP 5G Standalone (TS 23.501 § 5.3), terminal mobility and radio connection lifecycle are governed by two state machines maintained between the UE and the AMF:

* **Registration Management (RM) States**:
  * `RM-DEREGISTERED`: The UE is not registered with the 5G Core.
  * `RM-REGISTERED`: The UE is authenticated (5G-AKA), holds a valid **5G-GUTI** and security context ($K_{\text{AMF}}$), and keeps its PDU sessions while it moves between cells.
* **Connection Management (CM) States**:
  * `CM-CONNECTED`: The UE has an active N1/N2 signaling connection (`AMF-UE-NGAP-ID` and `RAN-UE-NGAP-ID`) and active N3 GTP-U tunnels between the serving gNodeB and UPF. Mobility in this state is done by **handover**.
  * `CM-IDLE`: The signaling connection and the N3 downlink binding are released (`AN Release`, 3GPP TS 23.502 § 4.2.6), while the UE IP addresses, PDU session contexts in SMF/UPF, and 5G-GUTI are kept. The UPF switches the downlink FAR to **buffer and notify the CP function (`BUFF` + `NOCP`)**. Mobility in this state is done by **cell reselection** followed by a Service Request (or a Mobility Registration Update if the TA changes).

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
              |   \  N3 GTP-U (before)                    N3 GTP-U (after)  /   |
              |    +-----------------------+       +------------------------+   |
              |                            |       |                            |
              | Uu (Cell 1)                v       v                Uu (Cell 2) |
              |                     +------+-------+------+                     |
              |                     |     Open5GS UPF     |                     |
              |                     |   10.5.0.40:2152    |                     |
              |                     +---------------------+                     |
              |                                                                 |
              +------------------> +-----------------------+ <------------------+
                                   |      UERANSIM UE      |
                                   |  (10.5.0.110)         |
                                   |  • 5G-TMSI 0xc000007a |
                                   |  • uesimtun0 / tun1   |
                                   +-----------------------+
```

The UERANSIM radio interface is a UDP link between the UE and gNodeB containers. The `coverage` command reports both cells with the same fixed signal value; in the absence of radio measurements, cell reselection is forced by stopping gNodeB 1.

---

## 2. End-to-End Sequence (as captured)

```mermaid
sequenceDiagram
    autonumber
    participant UE as UERANSIM UE
    participant gNB1 as gNodeB 1 (10.5.0.100)
    participant gNB2 as gNodeB 2 (10.5.0.101)
    participant AMF as Open5GS AMF (10.5.0.20)
    participant SMF as Open5GS SMF (10.5.0.30)
    participant UPF as Open5GS UPF (10.5.0.40)

    Note over UE,UPF: Phase A: Attachment & data via gNodeB 1 (frames 41-419)
    gNB1->>AMF: NGSetupRequest (gNB-ID=0x00000001, TAC=1)
    AMF-->>gNB1: NGSetupResponse
    UE->>gNB1: Registration + 2 PDU sessions (IPs 10.45.0.12, 10.45.1.12)
    gNB1->>UPF: N3 GTP-U uplink (TEID=0x0000f8a1)
    UPF-->>gNB1: N3 GTP-U downlink (TEID=0x00000001)

    Note over gNB2,AMF: Phase B: gNodeB 2 activation (frames 435/437)
    gNB2->>AMF: NGSetupRequest (gNB-ID=0x00000002, TAC=1)
    AMF-->>gNB2: NGSetupResponse

    Note over UE,UPF: Phase C: AN Release, CM-CONNECTED -> CM-IDLE (frames 486-506)
    gNB1->>AMF: UEContextReleaseRequest (triggered by nr-cli ue-release)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (upCnxState DEACTIVATED)
    SMF->>UPF: PFCP Session Modification x2 (downlink FAR: BUFF + NOCP)
    AMF->>gNB1: UEContextReleaseCommand
    gNB1-->>AMF: UEContextReleaseComplete

    Note over UE,gNB2: gNB1 container stopped -> only cell 2 remains
    Note over UE,UPF: Phase D: Service Request via gNodeB 2 (frames 582-597)
    UE->>gNB2: Service Request (5G-S-TMSI, Uplink data status PSI(1)=1)
    gNB2->>AMF: InitialUEMessage [Service Request] (mo-Data)
    AMF->>gNB2: InitialContextSetupRequest (new KgNB, Service Accept, PDU session 1 only)
    gNB2-->>AMF: InitialContextSetupResponse (DL tunnel 10.5.0.101 / 0x00000001)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (new gNB tunnel)
    SMF->>UPF: PFCP Session Modification (FAR FORW to 10.5.0.101 / 0x00000001)

    Note over UE,UPF: Phase E: Data via gNodeB 2, same UE IP (frames 608-656)
    gNB2->>UPF: N3 GTP-U uplink (TEID=0x0000f8a1)
    UPF-->>gNB2: N3 GTP-U downlink (TEID=0x00000001)
```

---

## 3. Wire-Level Dissection (`captures/5g_sa_idle_mobility.pcap`)

The capture has 686 frames over 22.5 s (2026-11-19, 15:16:48 UTC). Frames `24-27` and `105-108` are the PFCP modification and deletion of the sessions of the preceding registration; frames `667/669` correspond to the restoration of gNodeB 1 at the end of the test.

### 3.1 Dual gNodeB N2 Associations (`NGSetup`)

| Parameter | gNodeB 1 (`ueransim-gnb`) | gNodeB 2 (`ueransim-gnb2`) |
|---|---|---|
| **NGSetup Frames** | `41` (Req) / `43` (Resp) | `435` (Req) / `437` (Resp) |
| **N2 / N3 IPv4 Address** | `10.5.0.100` | `10.5.0.101` |
| **NR Cell Identity (NCI)** | `0x000000010` | `0x000000020` |
| **Tracking Area Code (TAC)**| `1` (PLMN `999-70`) | `1` (PLMN `999-70`) |
| **Supported Slice** | `SST: 1` | `SST: 1` |

### 3.2 N2 UE Context Release (`AN Release` — 3GPP TS 23.502 § 4.2.6)

* **Frame 486 (`UEContextReleaseRequest`)**: `10.5.0.100` -> `10.5.0.20`, `AMF-UE-NGAP-ID = 12`, `RAN-UE-NGAP-ID = 1`, cause `RadioNetwork: unspecified`. It is triggered by `nr-cli ... ue-release`, not by a radio event.
* **Frames 492-496 (PFCP Session Modification Request/Response, one per PDU session)**: the downlink FAR of both sessions changes to `BUFF` + `NOCP` (forwarding disabled).
* **Frames 505/506 (`UEContextReleaseCommand` / `Complete`)**: the UE enters `CM-IDLE`, keeping 5G-TMSI `0xc000007a` and IPs `10.45.0.12` / `10.45.1.12`.

### 3.3 NAS `Service Request` via gNodeB 2 (3GPP TS 23.502 § 4.2.3.2)

* **Frame 582 (`InitialUEMessage` / `Service Request`)**:
  * **Source**: `10.5.0.101` (gNodeB 2) -> `10.5.0.20` (AMF)
  * **RRC Establishment Cause**: `mo-Data`
  * **User Location Information**: NCI `0x000000020`
  * **5G-S-TMSI**: 5G-TMSI `0xc000007a`
  * **Uplink data status**: `PSI(1)` pending, `PSI(2)` not pending. **PDU session status**: both sessions active.
* **Frames 590/591 (`InitialContextSetupRequest` / `Response`)**: new $K_{\text{gNB}}$ for gNodeB 2, NAS `Service Accept`, and `PDUSessionResourceSetupListCxtReq` with **PDU session 1 only**. Session 2 (`ims`) keeps its context but its user plane is not reactivated in this capture.
* **Frames 596/597 (PFCP Session Modification Request/Response)**: downlink FAR of session 1 back to `FORW`, outer header `10.5.0.101`, TEID `0x00000001`.

### 3.4 N3 GTP-U Path Before vs. After

| Phase | Frames | Outer GTP-U Endpoints | Uplink TEID (UPF) | Downlink TEID (gNB) | Inner UE IPv4 Flow |
|---|---|---|---|---|---|
| **Before (via gNB1)** | `414 - 419` | `10.5.0.100` <-> `10.5.0.40` | `0x0000f8a1` | `0x00000001` | `10.45.0.12` <-> `10.45.0.1` |
| **After (via gNB2)** | `608 - 656` | `10.5.0.101` <-> `10.5.0.40` | `0x0000f8a1` | `0x00000001` | `10.45.0.12` <-> `10.45.0.1` |

The uplink TEID is allocated by the UPF and does not change. The downlink TEID is allocated by each gNodeB; both UERANSIM gNBs start their allocation at `0x00000001`, which is why the value is the same.

---

## 4. Wireshark Display Filters for Mobility Inspection

```bash
open -a Wireshark captures/5g_sa_idle_mobility.pcap
```

| Inspection Objective | Wireshark Display Filter |
|---|---|
| **All N2 NGAP procedures** | `ngap` |
| **UE Context Release (AN Release)** | `ngap.procedureCode == 41 \|\| ngap.procedureCode == 42` |
| **NAS Service Request & Service Accept** (enable `nas-5gs.null_decipher`) | `nas_5gs.mm.message_type == 0x4c \|\| nas_5gs.mm.message_type == 0x4e` |
| **Check that no handover messages exist** | `ngap.procedureCode in {10, 11, 12, 13, 25}` (returns 0 frames) |
| **gNodeB 1 GTP-U Traffic** | `gtp && ip.addr == 10.5.0.100` |
| **gNodeB 2 GTP-U Traffic** | `gtp && ip.addr == 10.5.0.101` |
| **N4 PFCP Session Modification** | `pfcp.msg_type == 52 \|\| pfcp.msg_type == 53` |

NGAP procedure codes used above (values from the Wireshark NGAP dissector, TS 38.413): 10 HandoverCancel, 11 HandoverNotification, 12 HandoverPreparation, 13 HandoverResourceAllocation, 25 PathSwitchRequest, 41 UEContextRelease, 42 UEContextReleaseRequest.
