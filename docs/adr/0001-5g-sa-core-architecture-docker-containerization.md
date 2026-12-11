# ADR-001: Adoption of a 5G Standalone Architecture with Containerised Network Functions

* **Status**: Accepted
* **Date**: 2026-11-05
* **Author**: António Nascimento

---

## 1. Context

The work requires an end-to-end 5G network that can be built, operated and analysed without radio hardware. The environment must:

1. operate without physical radio equipment;
2. represent the 3GPP Release 16/17 5G System architecture;
3. allow packet-level inspection of NGAP, NAS-5GS, PFCP, GTP-U and the HTTP/2 Service-Based Interfaces;
4. run reproducibly on a workstation with at least 8 GB of RAM.

Two questions had to be answered: which 5G deployment option to emulate (Non-Standalone, Option 3x, or Standalone, Option 2), and how to execute the network functions (native installation, virtual machines or containers).

---

## 2. Decision Drivers

* **Architectural completeness**: a native 5G control plane and user plane, so that registration, PDU session establishment, QoS, mobility and 5G-AKA can be studied on 5GC procedures.
* **Modularity**: each network function (AMF, SMF, UPF, AUSF, UDM, UDR, PCF, BSF, NRF) runs as a separate process, as in the Service-Based Architecture.
* **Reproducibility**: static addresses and explicit configuration files, identical across executions.
* **Resource footprint**: operation within 8–16 GB of RAM.
* **Observability**: all interfaces capturable at a single point.

---

## 3. Considered Options

| Option | Description | Assessment |
|---|---|---|
| A | 5G NSA with an LTE EPC (eNodeB, MME, SGW, PGW) and a secondary gNodeB | Control plane handled by the EPC; higher footprint; does not exercise the 5GC procedures that are the object of study |
| B | 5G SA in virtual machines | Full kernel access, but high memory overhead and more complex multi-node orchestration and capture |
| C | **5G SA with Open5GS and UERANSIM in Docker Compose** | Separate NF processes, low overhead, static addressing on one bridge network, capture on a single interface |

---

## 4. Decision

Option C is adopted:

* **Core network**: Open5GS 2.7.0, one container per NF. Control plane: NRF, AMF, SMF, AUSF, UDM, UDR, PCF and BSF. User plane: UPF with the TUN interface `ogstun`. Subscriber data: MongoDB, accessed through the UDR, with the Open5GS WebUI for administration.
* **RAN and UE**: UERANSIM 3.2.6, with two gNodeB containers (N2 towards the AMF, N3 towards the UPF) and one UE container (N1 through the gNodeB).
* **Network**: bridge `5g_sa_net` (`10.5.0.0/16`) with a fixed address per container, as specified in [architecture.md](../architecture.md).

---

## 5. Consequences

### Positive
* All N2, N3, N4 and SBI traffic crosses `5g_sa_net`, so a single capture on the bridge interface contains every procedure.
* The core is started with one command (`docker compose up -d`) and the RAN with the `ueransim` profile.
* RAN and core are decoupled; additional gNodeBs are added without changing the core configuration.

### Negative
* The UPF and the UE need `/dev/net/tun` and run in privileged mode to create TUN interfaces and apply traffic control.
* NGAP uses SCTP, which must be supported by the container host kernel (LinuxKit in Docker Desktop).
* The functional scope is bounded by UERANSIM: it implements no handover procedure and no network-initiated PDU Session Modification. These constraints determine [ADR-002](0002-qos-differentiation-with-two-pdu-sessions.md) and [ADR-003](0003-idle-mode-mobility-instead-of-handover.md).
