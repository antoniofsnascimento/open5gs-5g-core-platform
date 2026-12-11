# Operational Issues and Resolution

This document lists the operational issues identified in the deployment and operation of the platform, their cause, the resolution adopted and the means of verification. It serves as a troubleshooting checklist for the deployment and the experimental procedures.

---

## 1. Deployment

| # | Symptom | Cause | Resolution | Verification |
|---|---|---|---|---|
| 1 | UERANSIM containers terminate after start or ignore the `-c <config>` argument | The entrypoint script of the `gradiant/ueransim` image rewrites the arguments passed through `command:` | `entrypoint:` overridden with the binary (`nr-gnb`, `nr-ue`) and the configuration path | `docker logs ueransim-gnb` contains `NG Setup procedure is successful` |
| 2 | Open5GS network functions fail to start on Docker Desktop | Default file-descriptor limits; the UPF requires access to `/dev/net/tun`; the NFs resolve the database as `mongo` | `ulimits.nofile` of 65536 for all NFs; UPF in privileged mode with `/dev/net/tun`; network alias `mongo` for MongoDB | `docker compose ps` reports every NF as running |
| 3 | PDU Session Establishment fails because the SMF or the PCF is not selected | Open5GS 2.7.0 requires the BSF for the PCF binding and an `smf.info` entry (S-NSSAI and DNNs) for SMF selection | BSF added; `smf.info` declares SST 1 with DNNs `internet` and `ims` | `nr-cli ... ps-list` reports both sessions as `PS-ACTIVE` |
| 4 | The UE registers through gNodeB 2 when gNodeB 1 is expected | `gnbSearchList` contains both gNodeBs and both are active | `capture_traffic.sh` stops gNodeB 2 during the capture and restarts it afterwards | All NGAP frames of the capture originate from `10.5.0.100` |
| 14 | After a cold `docker compose up` the UE registers, but both PDU sessions fail; the AMF logs `No SMF Instance`, then `Try to discover [nnssf-nsselection]` and `Session Context is not in SMF` | Start-up race: the AMF learns about the SMF only through the NRF status notification. When the SMF registers in the NRF before the AMF has registered and subscribed, the notification is never sent; the AMF then asks the NSSF, which this core does not deploy | Health check on the AMF (registered in the NRF) and `depends_on: condition: service_healthy` on the SMF, so that the SMF always registers after the AMF subscription. Manual recovery on older deployments: `docker restart open5gs-smf` | The AMF log contains `[SMF] (NRF-notify) NF Profile updated`; `verify_attach.sh` passes after a cold start |

---

## 2. Signalling Analysis

| # | Symptom | Cause | Resolution | Verification |
|---|---|---|---|---|
| 5 | `Registration Accept` and `PDU Session Establishment Accept` are not decoded in Wireshark | NAS uses 5G-EA0 while the security header indicates ciphering; Wireshark does not assume null ciphering | NAS-5GS preference `nas-5gs.null_decipher` enabled (`tshark -o nas-5gs.null_decipher:TRUE`) | Filter `nas_5gs.mm.message_type == 0x42` returns frame 1612 of `5g_sa_registration.pcap` |
| 6 | Packet annotations are not preserved | The pcap format has no field for packet comments | Annotations written to a pcapng file (`scripts/annotate_capture.sh`) | `tshark -r captures/5g_sa_registration_annotated.pcapng -Y frame.comment` lists 23 frames |

---

## 3. Measurement

| # | Symptom | Cause | Resolution | Verification |
|---|---|---|---|---|
| 7 | During TCP transfers close to 1 Gbit/s the UE logs `Signal lost for cell[...]` and `Radio link failure detected`; afterwards one PDU session has no user plane | The simulated UE–gNodeB link (UDP) is saturated and its keep-alive messages are lost. After the failure the UE sends a Service Request only for the session with pending uplink data, so the other session remains without user plane while the UE is in CM-CONNECTED | TCP on the `ims` session paced at 200 Mbit/s; before each experiment both sessions are tested and the UE is restarted if necessary, with the event recorded in `retries.txt` | No radio link failure and no `retries.txt` in the reference runs (`results/qos/`) |
| 8 | An `iperf3` client waits indefinitely | `iperf3` 3.9 has no default timeout when a control message is lost | Each execution limited to 30 s, with `--connect-timeout` and up to three attempts | Failed attempts recorded in `retries.txt`; run reported as failed if a measurement is missing |
| 9 | `tc` reports `quantum of class ... is big` | With the HTB default `r2q` of 10 the class quantum exceeds its upper limit at the configured rates | `r2q 100` set on the root HTB qdisc | No warning in the output of `benchmark_qos.sh` |
| 10 | `benchmark_qos.sh` terminates with `unbound variable` on macOS | Bash 3.2 (macOS) treats the expansion of an empty array as unset under `set -u` | Expansion written as `${array[@]+"${array[@]}"}` | The procedure completes on macOS |

---

## 4. Mobility

| # | Symptom | Cause | Resolution | Verification |
|---|---|---|---|---|
| 11 | Downlink traffic to the UE is held after `ue-release` | In CM-IDLE the SMF sets the downlink FAR to buffer and notify (`BUFF` + `NOCP`) until the UE is reachable again | Expected behaviour; uplink data from the UE triggers a Service Request. As a precaution, IPv6 is disabled in the UE container so that no unsolicited IPv6 traffic triggers the Service Request before the test step | PFCP frames 492/494 of `5g_sa_idle_mobility.pcap` show `BUFF` + `NOCP`; the UE reports `CM-IDLE` |
| 12 | A handover between gNodeB 1 and gNodeB 2 cannot be triggered | UERANSIM 3.2.6 implements no handover or path switch procedure | Handover executed with PacketRusher (compose profile `handover`); idle-mode mobility kept on UERANSIM ([ADR-006](adr/0006-connected-mode-handover-with-packetrusher.md)) | `ngap.procedureCode in {11, 12, 13, 25}` returns the handover frames of `5g_sa_handover.pcap` |
| 15 | After the `packetrusher` container is recreated, gNodeB B fails with `SCTP dial failed: connection timed out` | `10.5.0.121` is added inside the container and never announced by Docker; with a new MAC address on each recreation the AMF keeps a stale ARP entry for it and its SCTP answers are lost | Fixed `mac_address` for the service, so both addresses always map to the same MAC | `docker exec open5gs-amf ip neigh` lists `10.5.0.120` and `10.5.0.121` with `02:42:0a:05:00:78`; three consecutive recreations reach NG Setup on both gNodeBs |
| 16 | A `ping` started before an Xn handover stops being answered, although the handover completes | PacketRusher brings up a new tunnel interface in the target gNodeB and keeps the old one; a socket opened before the handover stays bound to the old interface | Traffic measured with an independent probe every 0.1 s; any new connection uses the new tunnel at once | `verify_handover.sh` reports 80/80 probes answered in each handover |

---

## 5. Configuration Conformance

| # | Symptom | Cause | Resolution | Verification |
|---|---|---|---|---|
| 13 | A GBR 5QI (5QI 1) configured as the default 5QI of a session | TS 23.501 clause 5.7.2.7 requires the subscribed default 5QI to be Non-GBR | Voice session configured with 5QI 7 (Non-GBR) ([ADR-002](adr/0002-qos-differentiation-with-two-pdu-sessions.md)) | NGAP `fiveQI: 7` in frame 506 of `5g_sa_qos_differentiation.pcap` |
