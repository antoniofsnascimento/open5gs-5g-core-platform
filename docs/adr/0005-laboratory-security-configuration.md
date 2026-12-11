# ADR-005: Security Configuration of the Laboratory Deployment

* **Status**: Accepted
* **Date**: 2026-11-19
* **Author**: António Nascimento

---

## 1. Context

The platform is used to observe and analyse signalling, including NAS messages after the security context is established and the authentication exchange between the AUSF, UDM and UDR. Three configuration choices determine how much of this traffic is readable, and each has a security cost:

* **NAS ciphering.** Open5GS selects the first algorithm of `ciphering_order` supported by the UE. With 5G-EA0 first, NAS messages remain readable; with 128-5G-EA1/EA2 they are encrypted and cannot be decoded without the keys.
* **SUCI protection scheme.** Without a home network public key in the UE, the SUCI uses the null scheme and carries the MSIN in clear (TS 33.501 clauses 5.2.5 and 6.12.2).
* **SBI transport.** TS 33.501 clause 13.1.0 requires every NF to support mutually authenticated TLS and states that TLS shall be used within a PLMN unless network security is provided by other means. Without TLS, subscription keys and derived keys are readable on the SBI.

Two support components also require a decision: MongoDB runs without authentication, and the WebUI in development mode creates a default administrator account.

---

## 2. Decision

| Aspect | Configuration | Justification |
|---|---|---|
| NAS ciphering | `ciphering_order: [NEA0, NEA1, NEA2]` (5G-EA0 selected) | Keeps NAS readable for analysis; integrity protection (128-5G-IA2) remains active |
| SUCI | Null scheme | Allows the identity handling in the initial registration to be observed |
| SBI | HTTP/2 without TLS | Allows the 5G-AKA vectors to be read and the key hierarchy to be recomputed |
| MongoDB and WebUI | Published on `127.0.0.1` only | Prevents access from other hosts |

These choices are restricted to the isolated laboratory network. They are reported as security findings by `scripts/audit_security.sh` and in [security-audit.md](../security-audit.md).

---

## 3. Consequences

* NAS confidentiality, subscriber identity concealment and SBI confidentiality are not provided by this deployment.
* An operational deployment would place `NEA2`/`NEA1` before `NEA0`, provision the home network public key in the UE for ECIES Profile A or B, and enable TLS on the SBI.
* With ciphering enabled, NAS analysis in Wireshark would require the NAS keys.
