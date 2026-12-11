# 5G Standalone (SA) Mobility: Intra-AMF Handover (Xn and N2) and Idle-Mode Mobility

---

## 0. Scope

The mobility study moves a UE between two gNodeBs served by the same AMF and documents the signalling before, during and after the move. Two procedures are evaluated:

| Procedure | UE state | RAN emulator | Script | Capture |
|---|---|---|---|---|
| **Xn handover** (path switch) | `CM-CONNECTED` | PacketRusher v2.0.0 | `scripts/verify_handover.sh` | `captures/5g_sa_handover.pcap` |
| **N2 handover** | `CM-CONNECTED` | PacketRusher v2.0.0 | `scripts/verify_handover.sh` | `captures/5g_sa_handover.pcap` |
| **Idle-mode mobility** (Service Request through a new cell) | `CM-IDLE` | UERANSIM 3.2.6 | `scripts/verify_mobility.sh` | `captures/5g_sa_idle_mobility.pcap` |

UERANSIM 3.2.6, used for the rest of the platform, implements no handover procedure: the NGAP procedures in its *Feature Set* wiki page include neither handover nor path switch, and in issue #634 (https://github.com/aligungr/UERANSIM/issues/634) the maintainer states that the feature was cancelled. The AMF and SMF of Open5GS 2.7.0 do implement both handover types. The connected-mode handovers are therefore executed with PacketRusher (https://github.com/HewlettPackard/PacketRusher), which simulates two gNodeBs and a UE against the same core and triggers Xn and N2 handovers on demand ([ADR-006](adr/0006-connected-mode-handover-with-packetrusher.md)). The idle-mode procedure, evaluated first with UERANSIM ([ADR-003](adr/0003-idle-mode-mobility-instead-of-handover.md)), is kept as a complementary case.

| Aspect | Xn handover | N2 handover | Idle-mode mobility |
|---|---|---|---|
| When it happens | Active connection; the two gNodeBs have a direct Xn link | Active connection; no Xn link, the AMF relays the preparation | No active connection; the UE reselects a cell on its own |
| Who prepares it | Source and target gNodeB over Xn | Source gNodeB, AMF, target gNodeB over N2 | Nobody: the UE connects again when it has data |
| N2 messages | `PathSwitchRequest` / `Acknowledge` | `HandoverRequired`, `HandoverRequest`, `HandoverRequestAcknowledge`, `HandoverCommand`, `HandoverNotify`, `UEContextRelease` | `UEContextRelease*`, then `InitialUEMessage [Service Request]` and `InitialContextSetup` |
| N4 (SMF -> UPF) | One PFCP modification: downlink to the target | One PFCP modification after `HandoverNotify` | Buffering on release (`BUFF` + `NOCP`), forwarding on Service Request |
| Measured interruption | No probe lost (0/80) | No probe lost (0/80) | Downlink buffered until the Service Request |

---

## 1. 3GPP 5G Mobility & Connection Management Architecture

In 3GPP 5G Standalone (TS 23.501 § 5.3), terminal mobility and radio connection lifecycle are governed by two state machines maintained between the UE and the AMF:

* **Registration Management (RM) States**:
  * `RM-DEREGISTERED`: The UE is not registered with the 5G Core.
  * `RM-REGISTERED`: The UE is authenticated (5G-AKA), holds a valid **5G-GUTI** and security context ($K_{\text{AMF}}$), and keeps its PDU sessions while it moves between cells.
* **Connection Management (CM) States**:
  * `CM-CONNECTED`: The UE has an active N1/N2 signaling connection (`AMF-UE-NGAP-ID` and `RAN-UE-NGAP-ID`) and active N3 GTP-U tunnels between the serving gNodeB and UPF. Mobility in this state is done by **handover**.
  * `CM-IDLE`: The signaling connection and the N3 downlink binding are released (`AN Release`, 3GPP TS 23.502 § 4.2.6), while the UE IP addresses, PDU session contexts in SMF/UPF, and 5G-GUTI are kept. The UPF switches the downlink FAR to **buffer and notify the CP function (`BUFF` + `NOCP`)**. Mobility in this state is done by **cell reselection** followed by a Service Request (or a Mobility Registration Update if the TA changes).

---

## 2. Connected-Mode Handover (PacketRusher)

### 2.1 Topology

```
                         +---------------------------+
                         |  Open5GS AMF 10.5.0.20    |
                         +------+-------------+------+
                     N2 (NGAP)  |             |  N2 (NGAP)
          +---------------------+             +---------------------+
          |                                                         |
+---------+-----------+       Xn (internal to       +---------------+-----+
| gNodeB A  000101    | <----- PacketRusher) -----> | gNodeB B  000102    |
| N2/N3 10.5.0.120    |                             | N2/N3 10.5.0.121    |
+---------+-----------+                             +---------------+-----+
          |  N3 GTP-U                                    N3 GTP-U   |
          +----------------->  Open5GS UPF 10.5.0.40  <-------------+
                                       ^
                                       | N4 (PFCP)
                               Open5GS SMF 10.5.0.30
```

Both gNodeBs and the UE (`imsi-999700000000002`, DNN `internet`, 5QI 9) run in the `packetrusher` container (compose profile `handover`). gNodeB A owns the container address `10.5.0.120`; the container adds `10.5.0.121` for gNodeB B before PacketRusher starts. Both cells use TAC 1, so the move stays in the same tracking area and the same AMF. Handovers are triggered through the PacketRusher control socket (`packetrusher control --action xn-handover|ng-handover --target <gNB ID>`): there is no radio channel, so the trigger stands for the measurement report that would make a real gNodeB decide.

### 2.2 Procedure (`scripts/verify_handover.sh`)

1. Check that the core is ready: AMF registered in the NRF and SMF associated with the UPF over PFCP.
2. Provision the subscriber `imsi-999700000000002` (same K/OPc and QoS profiles as the UERANSIM UE).
3. Start both gNodeBs (two NG Setups) and register the UE through gNodeB A with one PDU session.
4. Check the user plane through gNodeB A (ICMP to the UPF gateway `10.45.0.1`).
5. **Xn handover A -> B** while ICMP probes run every 0.1 s through the PDU session.
6. **N2 handover B -> A** under the same traffic.

Each handover passes when the UE is served by the target gNodeB, keeps its IP address and the probes keep being answered. The probes are independent `ping` processes, because PacketRusher brings up a new tunnel interface in the target gNodeB and a socket opened before the handover can stay bound to the old one.

### 2.3 Xn Handover (TS 23.502 clause 4.9.1.2)

```mermaid
sequenceDiagram
    autonumber
    participant A as gNodeB A (source)
    participant B as gNodeB B (target)
    participant AMF as AMF
    participant SMF as SMF
    participant UPF as UPF
    Note over A,B: Preparation and execution over Xn (not on the N2 wire)
    B->>AMF: PathSwitchRequest (new DL tunnel 10.5.0.121 / 0x00000001)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (PathSwitchRequestTransfer)
    SMF->>UPF: PFCP Session Modification (DL FAR -> 10.5.0.121)
    UPF-->>SMF: PFCP Session Modification Response
    SMF-->>AMF: PathSwitchRequestAcknowledgeTransfer
    AMF-->>B: PathSwitchRequestAcknowledge
```

The source gNodeB hands the UE context to the target directly over Xn; only the final step, switching the downlink path in the core, involves the AMF. The UE does not register again, keeps its AMF-UE-NGAP-ID (9 in the capture), its PDU session and its IP address.

### 2.4 N2 Handover (TS 23.502 clause 4.9.1.3)

```mermaid
sequenceDiagram
    autonumber
    participant S as gNodeB B (source)
    participant T as gNodeB A (target)
    participant AMF as AMF
    participant SMF as SMF
    participant UPF as UPF
    S->>AMF: HandoverRequired (target 000101, cause handover-desirable-for-radio-reason)
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext (HandoverRequiredTransfer)
    AMF->>T: HandoverRequest (security context, PDU session, UL TEID 0x0000cbd5)
    T-->>AMF: HandoverRequestAcknowledge (DL tunnel 10.5.0.120 / 0x00000002)
    AMF->>S: HandoverCommand
    Note over S,T: The UE moves to the target cell
    T->>AMF: HandoverNotify
    AMF->>SMF: Nsmf_PDUSession_UpdateSMContext
    SMF->>UPF: PFCP Session Modification (DL FAR -> 10.5.0.120 / 0x00000002)
    AMF->>S: UEContextReleaseCommand (successful-handover)
    S-->>AMF: UEContextReleaseComplete
```

Without an Xn link, the AMF prepares the target cell before the UE moves: resources are reserved in gNodeB A, and only then is the UE told to leave gNodeB B. The old context is released once the UE has arrived.

### 2.5 Wire-Level Dissection (`captures/5g_sa_handover.pcap`)

The annotated version is `captures/5g_sa_handover_annotated.pcapng` (20 commented frames; Wireshark filter `frame.comment`).

| Frames | Message | Content |
|---|---|---|
| 73 / 81 | `NGSetupRequest` x2 | gNodeB A (`000101`, 10.5.0.120) and gNodeB B (`000102`, 10.5.0.121), TAC 1, PLMN 999-70 |
| 109 - 281 | Registration, 5G-AKA, PDU session | UL tunnel UPF 10.5.0.40 / `0x0000cbd5`, DL tunnel gNodeB A 10.5.0.120 / `0x00000001` |
| 381 | GTP-U | Traffic of UE 10.45.0.8 through gNodeB A |
| 391 | `PathSwitchRequest` | From gNodeB B: new DL tunnel 10.5.0.121 / `0x00000001` |
| 395 / 397 | PFCP Session Modification | Downlink FAR outer header 10.5.0.121 |
| 402 | `PathSwitchRequestAcknowledge` | Xn handover complete, 1.4 ms after the request |
| 403 | GTP-U | Same UE IP and UL TEID, now through gNodeB B |
| 732 | `HandoverRequired` | From gNodeB B, target `000101` |
| 740 / 741 | `HandoverRequest` / `Acknowledge` | gNodeB A allocates DL tunnel 10.5.0.120 / `0x00000002` |
| 748 | `HandoverCommand` | To gNodeB B |
| 749 - 752 | GTP-U | Uplink already through gNodeB A; downlink still sent to gNodeB B |
| 755 | `HandoverNotify` | From gNodeB A, 206 ms after the command |
| 759 / 761 | PFCP Session Modification | Downlink FAR outer header 10.5.0.120 / `0x00000002` |
| 766 | GTP-U | Downlink now through gNodeB A |
| 772 / 773 | `UEContextReleaseCommand` / `Complete` | Source released, cause `successful-handover` |

The N2 handover shows the expected order: the uplink moves as soon as the UE is in the target cell, and the downlink only after `HandoverNotify`, when the SMF updates the UPF. Until then the source gNodeB still receives the downlink packets, which is what data forwarding covers in a real network.

### 2.6 Results

Every execution of the final version of `verify_handover.sh` on a ready core, standalone or as stage 8 of `run_all_verifications.sh`, passed all six checks. In each handover the UE ended on the target gNodeB with the same IP address and 80 of 80 ICMP probes were answered, so any interruption was shorter than the 0.1 s probe interval.

---

## 3. Idle-Mode Mobility (UERANSIM)

The UE is moved to `CM-IDLE` on gNodeB 1, gNodeB 1 is stopped so that the only cell left is gNodeB 2, and the UE reconnects through gNodeB 2 with a NAS `Service Request`. The AMF, SMF, UPF, PDU session and UE IP address stay the same, and the SMF moves the N3 downlink tunnel to the new gNodeB.

### 3.1 Topology (UERANSIM)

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

### 3.2 End-to-End Sequence (as captured)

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

### 3.3 Wire-Level Dissection (`captures/5g_sa_idle_mobility.pcap`)

The capture has 686 frames over 22.5 s (2026-11-19, 15:16:48 UTC). Frames `24-27` and `105-108` are the PFCP modification and deletion of the sessions of the preceding registration; frames `667/669` correspond to the restoration of gNodeB 1 at the end of the test.

#### 3.3.1 Dual gNodeB N2 Associations (`NGSetup`)

| Parameter | gNodeB 1 (`ueransim-gnb`) | gNodeB 2 (`ueransim-gnb2`) |
|---|---|---|
| **NGSetup Frames** | `41` (Req) / `43` (Resp) | `435` (Req) / `437` (Resp) |
| **N2 / N3 IPv4 Address** | `10.5.0.100` | `10.5.0.101` |
| **NR Cell Identity (NCI)** | `0x000000010` | `0x000000020` |
| **Tracking Area Code (TAC)**| `1` (PLMN `999-70`) | `1` (PLMN `999-70`) |
| **Supported Slice** | `SST: 1` | `SST: 1` |

#### 3.3.2 N2 UE Context Release (`AN Release` — 3GPP TS 23.502 § 4.2.6)

* **Frame 486 (`UEContextReleaseRequest`)**: `10.5.0.100` -> `10.5.0.20`, `AMF-UE-NGAP-ID = 12`, `RAN-UE-NGAP-ID = 1`, cause `RadioNetwork: unspecified`. It is triggered by `nr-cli ... ue-release`, not by a radio event.
* **Frames 492-496 (PFCP Session Modification Request/Response, one per PDU session)**: the downlink FAR of both sessions changes to `BUFF` + `NOCP` (forwarding disabled).
* **Frames 505/506 (`UEContextReleaseCommand` / `Complete`)**: the UE enters `CM-IDLE`, keeping 5G-TMSI `0xc000007a` and IPs `10.45.0.12` / `10.45.1.12`.

#### 3.3.3 NAS `Service Request` via gNodeB 2 (3GPP TS 23.502 § 4.2.3.2)

* **Frame 582 (`InitialUEMessage` / `Service Request`)**:
  * **Source**: `10.5.0.101` (gNodeB 2) -> `10.5.0.20` (AMF)
  * **RRC Establishment Cause**: `mo-Data`
  * **User Location Information**: NCI `0x000000020`
  * **5G-S-TMSI**: 5G-TMSI `0xc000007a`
  * **Uplink data status**: `PSI(1)` pending, `PSI(2)` not pending. **PDU session status**: both sessions active.
* **Frames 590/591 (`InitialContextSetupRequest` / `Response`)**: new $K_{\text{gNB}}$ for gNodeB 2, NAS `Service Accept`, and `PDUSessionResourceSetupListCxtReq` with **PDU session 1 only**. Session 2 (`ims`) keeps its context but its user plane is not reactivated in this capture.
* **Frames 596/597 (PFCP Session Modification Request/Response)**: downlink FAR of session 1 back to `FORW`, outer header `10.5.0.101`, TEID `0x00000001`.

#### 3.3.4 N3 GTP-U Path Before vs. After

| Phase | Frames | Outer GTP-U Endpoints | Uplink TEID (UPF) | Downlink TEID (gNB) | Inner UE IPv4 Flow |
|---|---|---|---|---|---|
| **Before (via gNB1)** | `414 - 419` | `10.5.0.100` <-> `10.5.0.40` | `0x0000f8a1` | `0x00000001` | `10.45.0.12` <-> `10.45.0.1` |
| **After (via gNB2)** | `608 - 656` | `10.5.0.101` <-> `10.5.0.40` | `0x0000f8a1` | `0x00000001` | `10.45.0.12` <-> `10.45.0.1` |

The uplink TEID is allocated by the UPF and does not change. The downlink TEID is allocated by each gNodeB; both UERANSIM gNBs start their allocation at `0x00000001`, which is why the value is the same.

---

## 4. Wireshark Display Filters

| Inspection Objective | Wireshark Display Filter |
|---|---|
| **Annotated handover frames** (`5g_sa_handover_annotated.pcapng`) | `frame.comment` |
| **Xn path switch** | `ngap.procedureCode == 25` |
| **N2 handover** (preparation, resource allocation, notification) | `ngap.procedureCode in {11, 12, 13}` |
| **Signalling of the handover capture without PFCP heartbeats** | `ngap \|\| (pfcp && pfcp.msg_type >= 50)` |
| **GTP-U through gNodeB A / B** | `gtp && ip.addr == 10.5.0.120` / `gtp && ip.addr == 10.5.0.121` |
| **UE Context Release (AN Release)** | `ngap.procedureCode == 41 \|\| ngap.procedureCode == 42` |
| **NAS Service Request & Service Accept** (enable `nas-5gs.null_decipher`) | `nas_5gs.mm.message_type == 0x4c \|\| nas_5gs.mm.message_type == 0x4e` |
| **N4 PFCP Session Modification** | `pfcp.msg_type == 52 \|\| pfcp.msg_type == 53` |

NGAP procedure codes (Wireshark NGAP dissector, TS 38.413): 10 HandoverCancel, 11 HandoverNotification, 12 HandoverPreparation, 13 HandoverResourceAllocation, 25 PathSwitchRequest, 41 UEContextRelease, 42 UEContextReleaseRequest.

---

## 5. Limitations

* The handover is triggered by command, not by radio measurements: neither emulator models the radio channel.
* The Xn messages exchanged between the two PacketRusher gNodeBs (XnAP Handover Request, SN Status Transfer, UE Context Release) stay inside the process; only the N2 part of the Xn handover is on the wire.
* Data forwarding from the source to the target gNodeB during the N2 handover is not observable as a separate tunnel.
* The handover test uses one UE with one PDU session (`internet`); the two-session QoS scenario runs on UERANSIM.
