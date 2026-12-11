# ADR-006: Connected-Mode Intra-AMF Handover with PacketRusher

* **Status**: Accepted (supersedes [ADR-003](0003-idle-mode-mobility-instead-of-handover.md) for connected-mode mobility)
* **Date**: 2026-12-11
* **Author**: António Nascimento

---

## 1. Context

The mobility phase requires a second gNodeB, a handover condition between the two gNodeBs and the signalling captured before and after the handover. ADR-003 replaced the handover with idle-mode mobility because UERANSIM 3.2.6 implements no handover procedure. That limitation belongs to the RAN emulator, not to the core: the AMF and SMF of Open5GS 2.7.0 handle the NGAP `PathSwitchRequest` (Xn handover) and the `HandoverRequired` ... `HandoverNotify` sequence (N2 handover), TS 23.502 clause 4.9.1.

PacketRusher (HPE, https://github.com/HewlettPackard/PacketRusher) is an open-source gNodeB and UE simulator whose feature list includes Xn and N2 handover between simulated gNodeBs with PDU session continuity. Version 2.0.0 is published as a container image (`ghcr.io/hewlettpackard/packetrusher:v2.0.0`), runs several gNodeBs in one process, exposes a control socket to trigger a handover on a running UE, and provides a userspace GTP-U backend that needs no kernel module.

---

## 2. Considered Options

| Option | Description | Assessment |
|---|---|---|
| A | Keep idle-mode mobility only (ADR-003) | Does not meet the phase criterion: no handover signalling |
| B | Replace UERANSIM with PacketRusher in the whole platform | The PacketRusher configuration has a single DNN per UE; the two-session QoS study (`internet` and `ims`) and the existing captures rely on UERANSIM |
| C | **Add PacketRusher next to UERANSIM, only for the handover study** | Meets the criterion with the same core, network and subscriber model; the other phases stay unchanged |
| D | OpenAirInterface or srsRAN with simulated radio | Heavier images and radio simulation not needed for N2/N4 signalling |

---

## 3. Decision

Option C is adopted:

* service `packetrusher` in `docker-compose.yaml`, compose profile `handover`, gNodeB A `000101` at `10.5.0.120` and gNodeB B `000102` at `10.5.0.121` (address added inside the container), TAC 1;
* fixed MAC address on the service: the second address is never announced by Docker, so a new MAC on every recreation would leave a stale ARP entry in the AMF and the SCTP association of gNodeB B would time out;
* subscriber `imsi-999700000000002`, provisioned with the same profiles as the UERANSIM UE;
* `scripts/verify_handover.sh` runs an Xn handover A -> B and an N2 handover B -> A under ICMP traffic and checks the serving gNodeB, the UE address and the answered probes; `--capture` records `captures/5g_sa_handover.pcap`.

---

## 4. Consequences

* The capture contains the complete N2 view of both handover types and the N4 path updates of the SMF; `scripts/annotate_capture.sh handover` writes the annotated pcapng.
* Two RAN emulators coexist; they use different addresses (`10.5.0.100-110` and `10.5.0.120-121`) and different subscribers and can run at the same time.
* The handover is triggered by command; there are no radio measurements and the Xn messages between the two simulated gNodeBs are not on the wire.
* Idle-mode mobility (ADR-003, `scripts/verify_mobility.sh`) is kept, because it shows the `CM-IDLE` path (buffering in the UPF and Service Request) that the handover does not cover.
