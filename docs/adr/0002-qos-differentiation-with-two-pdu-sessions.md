# ADR-002: QoS Differentiation with Two PDU Sessions and Non-GBR Default 5QIs

* **Status**: Accepted
* **Date**: 2026-11-19
* **Author**: António Nascimento

---

## 1. Context

The QoS study requires two traffic flows with different 5QIs, representative of voice and of video/data traffic, whose latency and jitter can be compared.

In the 5G System, additional QoS flows are normally created inside an existing PDU session by a PCC rule, which the SMF signals to the UE with a network-initiated `PDU Session Modification Command`. UERANSIM 3.2.6 does not support PDU session modification (UERANSIM wiki, *Feature Set*: "PDU session modification" is listed among the features not implemented), so this mechanism is not available.

The 5QI of the default QoS flow of a session is taken from the subscription. TS 23.501 V17.9.0 clause 5.7.2.7 states that the subscribed default 5QI "shall be a Non-GBR 5QI from the standardized value range". GBR values such as 5QI 1 (conversational voice) are therefore not admissible as default 5QIs.

---

## 2. Considered Options

| Option | Description | Assessment |
|---|---|---|
| A | One PDU session, with a dedicated QoS flow created by a PCC rule | Requires network-initiated PDU Session Modification, not supported by UERANSIM |
| B | Two PDU sessions, voice session with 5QI 1 as default 5QI | Feasible in Open5GS, but contradicts TS 23.501 clause 5.7.2.7 and produces a GBR flow without GBR QoS Flow Information |
| C | **Two PDU sessions on two DNNs, each with a Non-GBR default 5QI: 5QI 9 and 5QI 7** | Conformant and supported by both Open5GS and UERANSIM |

---

## 3. Decision

Option C is adopted. The subscriber has two sessions in slice SST 1:

| DNN | 5QI | Characteristics (TS 23.501 Table 5.7.4-1) | ARP | Session-AMBR (UL / DL) |
|---|---|---|---|---|
| `internet` | 9 | Non-GBR, priority level 90, PDB 300 ms, PER 10<sup>-6</sup>; buffered video, TCP-based services | 8, may be pre-empted | 50 / 100 Mbit/s |
| `ims` | 7 | Non-GBR, priority level 70, PDB 100 ms, PER 10<sup>-3</sup>; voice, live video, interactive gaming | 1, may pre-empt, not pre-emptable | 1 / 1 Gbit/s |

The SMF allocates addresses from separate pools (`10.45.0.0/24` and `10.45.1.0/24`) and UERANSIM exposes each session on its own TUN interface (`uesimtun0`, `uesimtun1`).

---

## 4. Consequences

* Each session carries a single QoS flow (QFI 1); the two flows are distinguished by their GTP-U tunnels and IP address pools rather than by QFI.
* The voice flow is Non-GBR; no guaranteed bit rate is reserved.
* The 5QI, ARP and Session-AMBR of each session are visible in the PFCP and NGAP messages of `captures/5g_sa_qos_differentiation.pcap`.
* The effect of the 5QI on packet scheduling is evaluated according to [ADR-004](0004-qos-measurement-methodology.md).
