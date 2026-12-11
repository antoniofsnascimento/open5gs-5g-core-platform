# ADR-003: Evaluation of Idle-Mode Mobility in Place of Intra-AMF Handover

* **Status**: Superseded by [ADR-006](0006-connected-mode-handover-with-packetrusher.md) for connected-mode mobility; idle-mode mobility is kept as a complementary procedure
* **Date**: 2026-11-19
* **Author**: António Nascimento

---

## 1. Context

The mobility study targets an intra-AMF handover between two gNodeBs, with signalling captured before, during and after the procedure. In the 5G System this corresponds either to an Xn-based handover, completed by an NGAP `PathSwitchRequest`, or to an N2-based handover (`HandoverRequired`, `HandoverRequest`, `HandoverCommand`, `HandoverNotify`), TS 23.502 clause 4.9.1.

UERANSIM 3.2.6 implements none of these procedures:

* the NGAP procedures listed in the UERANSIM wiki (*Feature Set*) do not include handover or path switch;
* the release notes of version 3.2.6 do not mention handover;
* in issue #634 of the UERANSIM repository (May 2023) the maintainer states that the project is no longer actively developed and that the handover feature was cancelled;
* the gNodeB command-line interface offers no command to trigger a handover.

---

## 2. Considered Options

| Option | Description | Assessment |
|---|---|---|
| A | Replace UERANSIM with another RAN emulator that supports handover | Changes the toolchain of the whole platform; outside the scope of the work |
| B | Use a third-party UERANSIM fork with experimental N2 handover | No released version; behaviour not verifiable |
| C | **Evaluate the mobility procedure that UERANSIM supports: idle-mode mobility with UE Context Release and Service Request through a second gNodeB** | Executable with the existing platform; exercises the AMF, SMF and UPF path update for a moving UE |

---

## 3. Decision

Option C is adopted. The procedure (`scripts/verify_mobility.sh`) is:

1. registration and two PDU sessions through gNodeB 1;
2. activation of gNodeB 2 (same TAC);
3. release of the UE context on gNodeB 1 (`UEContextReleaseRequest`, transition to CM-IDLE; the UPF buffers downlink traffic);
4. removal of gNodeB 1, so that gNodeB 2 is the only cell available;
5. uplink data, which triggers a NAS `Service Request` through gNodeB 2 and the transfer of the N3 downlink tunnel to gNodeB 2;
6. verification that the UE addresses are unchanged and that the user plane works through gNodeB 2.

---

## 4. Consequences

* The captured trace (`captures/5g_sa_idle_mobility.pcap`) contains no handover messages; documents and results describe the procedure as idle-mode mobility.
* Cell reselection is forced by removing gNodeB 1, because the UERANSIM radio link provides no signal measurements.
* Connected-mode mobility, data forwarding between gNodeBs and handover interruption time cannot be evaluated.
* Only the PDU sessions indicated in the Service Request have their user plane reactivated.
