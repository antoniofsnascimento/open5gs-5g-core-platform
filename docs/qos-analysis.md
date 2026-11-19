# 5G Standalone (SA) Quality of Service (QoS) & 5QI Traffic Differentiation

---

## 1. 3GPP 5G QoS Architecture (TS 23.501 § 5.7)

Unlike 4G LTE/EPC—which relies on EPS Bearers as the finest granularity of Quality of Service—the 5G Standalone (5G SA) system introduces a flow-based **QoS Flow** model.

### 1.1 Fundamental 3GPP QoS Constructs

* **QoS Flow & QFI (QoS Flow Identifier)**:
  The finest granularity of QoS differentiation within a PDU Session. Every user-plane packet traversing the **N3 (GTP-U)** interface between the gNodeB and UPF carries a 6-bit **QFI** inside the GTP-U **PDU Session Container Extension Header** (3GPP TS 38.415).
* **5QI (5G QoS Identifier)**:
  A scalar pointer indexing standardized 3GPP QoS characteristics:
  * **Resource Type**: Non-GBR (Non-Guaranteed Bit Rate), GBR (Guaranteed Bit Rate), or Delay-Critical GBR.
  * **Default Priority Level**: Lower numeric values indicate higher scheduling priority across the NG-RAN and UPF.
  * **Packet Delay Budget (PDB)**: Upper bound for end-to-end packet delay between UE and UPF.
  * **Packet Error Rate (PER)**: Upper bound for non-congestion packet losses.
* **ARP (Allocation and Retention Priority)**:
  Determines admission control and preemption order during radio or core resource contention:
  * `Priority Level` (1 to 15, where 1 is highest priority).
  * `Pre-emption Capability` (`Enabled` / `Disabled`): Ability to preempt lower-priority flows.
  * `Pre-emption Vulnerability` (`Enabled` / `Disabled`): Susceptibility to being dropped by higher-priority flows.
* **Session-AMBR (Aggregate Maximum Bit Rate)**:
  Limits the aggregate bit rate across all Non-GBR QoS flows of a specific PDU Session, enforced via **N4 PFCP QoS Enforcement Rules (QER)** on the UPF and NAS Session Management rules on the UE.

---

## 2. Implemented Dual-Session 5QI Differentiation Topology

To evaluate and benchmark multi-service differentiation without interference from UERANSIM's lack of network-initiated `PDU Session Modification Command` support, the platform establishes **two concurrent PDU Sessions** on the UE, each bound to a distinct Data Network Name (DNN), IPv4 pool, 5QI class, ARP policy, and Session-AMBR:

```
+---------------------------------------------------------------------------------------------------+
|                                   UERANSIM UE (imsi-999700000000001)                              |
|                                                                                                   |
|  +-------------------------------------------+     +-------------------------------------------+  |
|  | PDU Session 1: uesimtun0 (10.45.0.0/24)   |     | PDU Session 2: uesimtun1 (10.45.1.0/24)   |  |
|  |  • DNN: internet (Best-Effort MBB)        |     |  • DNN: ims (Conversational Voice / VoNR) |  |
|  |  • 5QI: 9 (Non-GBR, PDB 300ms, PER 10^-6) |     |  • 5QI: 1 (GBR/RT, PDB 100ms, PER 10^-2)  |  |
|  |  • ARP: Priority 8 (Pre-empt Vuln: Yes)   |     |  • ARP: Priority 1 (Pre-empt Cap: Yes)    |  |
|  |  • Session-AMBR: 100 Mbps DL / 50 Mbps UL |     |  • Session-AMBR: 1000 Mbps DL / 1000M UL  |  |
|  +---------------------+---------------------+     +---------------------+---------------------+  |
+------------------------|-------------------------------------------------|------------------------+
                         | N3 GTP-U Tunnel 1                               | N3 GTP-U Tunnel 2
                         | (UL TEID 0x8c37 / DL TEID 0x01)                 | (UL TEID 0x5a07 / DL TEID 0x02)
                         v                                                 v
+---------------------------------------------------------------------------------------------------+
|                             Open5GS UPF (10.5.0.40 / ogstun 10.45.0.1)                            |
|  • PFCP QER 1 (internet): MBR 100,000 kbps DL / 50,000 kbps UL | HTB Class 1:20 (Prio 5, BFIFO)   |
|  • PFCP QER 2 (ims):      MBR 1,000,000 kbps DL / 1,000,000 UL | HTB Class 1:10 (Prio 1, SFQ)     |
+---------------------------------------------------------------------------------------------------+
```

### 2.1 Standardized 3GPP 5QI Profile Comparison

| Attribute | Session 1 (`internet`) | Session 2 (`ims`) | 3GPP Reference |
|---|---|---|---|
| **UE Virtual Interface** | `uesimtun0` (`10.45.0.x/32`) | `uesimtun1` (`10.45.1.x/32`) | UERANSIM TUN Driver |
| **5G QoS Identifier (5QI)** | **5QI 9** | **5QI 1** | 3GPP TS 23.501 Table 5.7.4-1 |
| **Service Profile** | Best-Effort MBB / Web / Bulk TCP | Conversational Voice (VoNR) / Real-Time | 3GPP TS 23.501 § 5.7.4 |
| **5QI Priority Level** | `90` (Lowest Non-GBR priority) | `20` (High real-time priority) | 3GPP TS 23.501 § 5.7.3.3 |
| **Packet Delay Budget (PDB)** | `300 ms` | `100 ms` | 3GPP TS 23.501 § 5.7.3.4 |
| **Packet Error Rate (PER)** | $10^{-6}$ | $10^{-2}$ | 3GPP TS 23.501 § 5.7.3.5 |
| **ARP Priority Level** | `8` | `1` (Highest admission priority) | 3GPP TS 23.501 § 5.7.2.2 |
| **ARP Pre-emption Capability** | `Disabled` (`1`) | `Enabled` (`2`) | 3GPP TS 38.413 § 9.3.1.18 |
| **ARP Pre-emption Vulnerability**| `Enabled` (`2`) | `Disabled` (`1`) | 3GPP TS 38.413 § 9.3.1.18 |
| **Session-AMBR (Downlink)** | `100 Mbps` (`100,000 kbps`) | `1 Gbps` (`1,000,000 kbps`) | 3GPP TS 23.501 § 5.7.2.6 |
| **Session-AMBR (Uplink)** | `50 Mbps` (`50,000 kbps`) | `1 Gbps` (`1,000,000 kbps`) | 3GPP TS 23.501 § 5.7.2.6 |

---

## 3. Wire-Level Signaling Dissection (`captures/5g_sa_qos_differentiation.pcap`)

The multi-session capture file [5g_sa_qos_differentiation.pcap](../captures/5g_sa_qos_differentiation.pcap) records the simultaneous setup and user-plane operation of both QoS-differentiated PDU sessions.

### 3.1 N4 PFCP QoS Enforcement Rules (SMF $\rightarrow$ UPF)

During PDU session establishment, the SMF programs the UPF with a dedicated **Create QER (QoS Enforcement Rule)** Information Element for each session:

* **Frame 480 (`PFCP Session Establishment Request` — DNN `internet`)**:
  * `Network Instance`: `internet`
  * `UE IPv4 Address`: `10.45.0.8`
  * `Create QER`:
    * `QER ID`: `1`
    * `QFI`: `0x01`
    * `UL MBR`: `50000` (50,000 kbps = 50 Mbps)
    * `DL MBR`: `100000` (100,000 kbps = 100 Mbps)
* **Frame 516 (`PFCP Session Establishment Request` — DNN `ims`)**:
  * `Network Instance`: `ims`
  * `UE IPv4 Address`: `10.45.1.8`
  * `Create QER`:
    * `QER ID`: `1`
    * `QFI`: `0x01`
    * `UL MBR`: `1000000` (1,000,000 kbps = 1 Gbps)
    * `DL MBR`: `1000000` (1,000,000 kbps = 1 Gbps)

### 3.2 N2 NGAP PDU Session Resource Setup (AMF $\rightarrow$ gNodeB)

The AMF forwards the negotiated QoS profiles and Session-AMBR limits to the gNodeB inside `PDUSessionResourceSetupRequest`:

| NGAP Field | Frame 519 (PDU Session 1: `internet`) | Frame 526 (PDU Session 2: `ims`) |
|---|---|---|
| `ngap.pDUSessionID` | `1` | `2` |
| `ngap.qosFlowIdentifier` | `1` | `1` |
| `ngap.fiveQI` | **`9`** | **`1`** |
| `ngap.priorityLevelARP` | **`8`** | **`1`** |
| `ngap.pDUSessionAggregateMaximumBitRateDL` | **`100000000` bps (100 Mbps)** | **`1000000000` bps (1 Gbps)** |
| `ngap.pDUSessionAggregateMaximumBitRateUL` | **`50000000` bps (50 Mbps)** | **`1000000000` bps (1 Gbps)** |

### 3.3 N3 GTP-U Tunnel Separation (gNodeB $\leftrightarrow$ UPF)

| Session / Flow | Frames | Outer GTP-U Endpoints | Uplink TEID | Downlink TEID | Inner IPv4 Flow |
|---|---|---|---|---|---|
| **Session 1 (`internet` — 5QI 9)** | `592 - 614` | `10.5.0.100` $\leftrightarrow$ `10.5.0.40` | `0x00008c37` | `0x00000001` | `10.45.0.8` $\leftrightarrow$ `10.45.0.1` |
| **Session 2 (`ims` — 5QI 1)** | `632 - 701` | `10.5.0.100` $\leftrightarrow$ `10.5.0.40` | `0x00005a07` | `0x00000002` | `10.45.1.8` $\leftrightarrow$ `10.45.0.1` |

---

## 4. Experimental Benchmark Results (`scripts/benchmark_qos.sh`)

The automated benchmark suite (`./scripts/benchmark_qos.sh`) couples the native Open5GS UPF PFCP QER token-bucket policer with Linux Traffic Control (`tc` HTB priority classes + SFQ on 5QI 1 and TBF/BFIFO on 5QI 9) and executes three empirical evaluations using `iperf3` and `ping`:

### 4.1 Consolidated Experimental Measurements

| Metric | Session 1: `internet` (5QI 9 Best-Effort) | Session 2: `ims` (5QI 1 Real-Time) | Observed Differentiation Factor |
|---|---|---|---|
| **Provisioned Session-AMBR (UL / DL)** | `50 Mbps` / `100 Mbps` | `1000 Mbps` / `1000 Mbps` | 20x UL / 10x DL Policy Ratio |
| **Measured TCP Uplink Throughput** | **`47.49 Mbps`** | **`860.18 Mbps`** | **18.1x higher Uplink throughput** |
| **Measured TCP Downlink Throughput** | **`92.08 Mbps`** | **`938.50 Mbps`** | **10.2x higher Downlink throughput** |
| **Real-Time VoNR UDP Stream Jitter** | **`0.230 ms`** (0% loss) | **`0.137 ms`** (0% loss) | **40.4% lower packet jitter** |
| **Loaded ICMP RTT (Under Saturation)** | **`16.391 ms`** | **`1.222 ms`** | **13.4x lower latency under load** |

### 4.2 Technical Interpretation of Results

1. **Precision of 3GPP Session-AMBR & PFCP QER Policing**:
   * On `uesimtun0` (5QI 9), measured TCP throughput reaches **47.49 Mbps Uplink** (95.0% of the 50 Mbps AMBR limit) and **92.08 Mbps Downlink** (92.1% of the 100 Mbps AMBR limit), accounting for TCP/IP and GTP-U header overhead.
   * On `uesimtun1` (5QI 1), traffic reaches **860.18 Mbps Uplink** and **938.50 Mbps Downlink** against the 1 Gbps policy ceiling.
2. **Isolation of Real-Time Traffic Under Best-Effort Saturation (Bufferbloat Protection)**:
   * When `uesimtun0` (5QI 9) is saturated by a bulk TCP download, its buffer fills (`bfifo`), causing in-band ICMP RTT on `uesimtun0` to rise from ~1.2 ms to **16.391 ms**.
   * Simultaneously, ICMP probes transmitted across `uesimtun1` (5QI 1, scheduled in HTB Priority 1 with SFQ) bypass the congested best-effort queue completely, maintaining an ultra-low RTT of **1.222 ms**—well below the 3GPP 5QI 1 Packet Delay Budget (100 ms).

---

## 5. Wireshark Display Filters for 5G QoS Inspection

Open the multi-session QoS capture in Wireshark:

```bash
open -a Wireshark captures/5g_sa_qos_differentiation.pcap
```

| Inspection Objective | Wireshark Display Filter |
|---|---|
| **Compare 5QI Values in NGAP Setup** | `ngap.fiveQI == 1 \|\| ngap.fiveQI == 9` |
| **Inspect Session-AMBR in NGAP** | `ngap.pDUSessionAggregateMaximumBitRateDL` |
| **Inspect ARP Priority & Pre-emption** | `ngap.priorityLevelARP` |
| **Inspect N4 PFCP QER Bitrate Rules** | `pfcp.msg_type == 50` |
| **Filter 5QI 9 (`internet`) User-Plane GTP-U** | `gtp && ip.addr == 10.45.0.8` |
| **Filter 5QI 1 (`ims`) User-Plane GTP-U** | `gtp && ip.addr == 10.45.1.8` |
