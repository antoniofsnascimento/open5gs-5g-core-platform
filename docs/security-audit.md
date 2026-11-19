# 5G Standalone (SA) Security Audit: 5G-AKA Key Hierarchy & Cryptographic Verification

---

## 1. 3GPP 5G Security Architecture (TS 33.501 & TS 35.206)

The 5G Standalone (5G SA) security architecture introduces major cryptographic advancements over 4G LTE/EPS-AKA:
1. **Subscription Identity Privacy (SUCI vs. IMSI)**:
   In 4G LTE, an initial attach transmitted the permanent IMSI in cleartext over the radio interface, enabling passive IMSI-catcher attacks. In 5G SA, the UE transmits a **SUCI (Subscription Concealed Identifier)** containing the Home Network Routing Indicator and Protection Scheme ID, while subsequent signaling procedures (`Service Request`, `Registration Update`) use a dynamically rotated **5G-GUTI / 5G-S-TMSI**.
2. **Home Network Authentication Control ($HXRES^*$ vs. $XRES^*$)**:
   Unlike 4G—where the serving MME received the plaintext expected response ($XRES$) directly from the HSS—in 5G-AKA the **AUSF** withholds $XRES^*$, $K_{\text{AUSF}}$, and the de-concealed SUPI from the serving **AMF/SEAF**. The AMF only receives the SHA-256 hash **$HXRES^*$** (`Frame 1478`) and must forward the UE's **$RES^*$** (`Frame 1485`) back to the AUSF for final Home Network verification before receiving **$K_{\text{SEAF}}$** (`Frame 1504`).
3. **Domain-Separated Key Hierarchy**:
   Every key is cryptographically bound to the **Serving Network Name** ($\text{SNN} = \text{"5G:mnc070.mcc999.3gppnetwork.org"}$) via HMAC-SHA-256 Key Derivation Functions (KDFs, 3GPP TS 33.220), preventing key reuse across different serving networks.

---

## 2. 3GPP TS 33.501 Key Derivation Hierarchy

```mermaid
flowchart TD
    Root["USIM / UDR Permanent Credentials<br/>K = 465b5ce8b199b49faa5f0a2ee238a6bc<br/>OPc = e8ed289deba952e4283b54e88e6183ca<br/>SQN = 000000000221 | AMF = 8000"]
    Rand["UDM Random Challenge<br/>RAND = 604011444eff4b5dff3b8204af951d60"]

    Root --> Milenage["Milenage f1..f5 (3GPP TS 35.206)<br/>AES-128-ECB Kernel"]
    Rand --> Milenage

    Milenage --> Autn["AUTN = (SQN ⊕ AK) || AMF || MAC-A<br/>4f8cc04257d78000c6c535e8b2f24458"]
    Milenage --> CKIK["128-bit CK || 128-bit IK + 64-bit RES"]

    CKIK --> Kausf["Annex A.2 (FC = 0x6A, SNN, SQN⊕AK)<br/>256-bit K_AUSF (Home Network Root)<br/>d14520d74abc1c77...b606ff04d23ab30e"]
    CKIK --> XresStar["Annex A.4 (FC = 0x6B, SNN, RAND, RES)<br/>128-bit XRES* / RES*<br/>7ecbaf29ee9744a930eca3d204796663"]

    XresStar --> HxresStar["Annex A.5: SHA-256(RAND || XRES*)[128..255]<br/>128-bit HXRES* (Delivered to AMF)<br/>10cfd89cae99de41816d60e91399b387"]

    Kausf --> Kseaf["Annex A.6 (FC = 0x6C, SNN)<br/>256-bit K_SEAF (Anchor Key)<br/>ccae3b39def95c28...bd1aacd909fd21ca"]

    Kseaf --> Kamf["Annex A.7 (FC = 0x6D, SUPI, ABBA=0x0000)<br/>256-bit K_AMF (Core Mobility Key)<br/>3ce78c751132d1dd...fd1ddd87bca436c0"]

    Kamf --> KnasInt["Annex A.8 (FC = 0x69, 0x02, 0x02)<br/>128-bit K_NASint (128-5G-IA2 AES-CMAC)<br/>3b506721c745dc2fcba8fe5688c812d0"]
    Kamf --> KnasEnc["Annex A.8 (FC = 0x69, 0x01, 0x00)<br/>128-bit K_NASenc (5G-EA0)<br/>301bd88dcb68efeb759c248a6ae48f46"]
    Kamf --> Kgnb["Annex A.9 (FC = 0x6E, UL_COUNT=0, Access=0x01)<br/>256-bit K_gNB (Access Stratum Root Key)<br/>760bb5a411e8586a...286b7b8bd7ff6969"]
```

---

## 3. Mathematical Verification of Captured 5G-AKA Vectors

The automated security audit script ([scripts/audit_security.sh](../scripts/audit_security.sh)) independently recomputes every cryptographic vector from the root secret $K$ and verifies bit-for-bit equality against the packet trace ([captures/5g_sa_registration.pcap](../captures/5g_sa_registration.pcap)):

### 3.1 KDF Specification Equations (3GPP TS 33.501 Annex A)

All 5G key derivations use $\text{KDF}(K, S) = \text{HMAC-SHA-256}(K, S)$, where $S = \text{FC} \parallel P_0 \parallel L_0 \parallel P_1 \parallel L_1 \dots$:

1. **Milenage Authentication Token ($\text{AUTN}$, TS 35.206)**:
   $$\text{AUTN} = (\text{SQN} \oplus \text{AK}) \parallel \text{AMF} \parallel f_1(K, \text{RAND}, \text{SQN}, \text{AMF}, OP_c)$$
2. **AUSF Master Key ($K_{\text{AUSF}}$, Annex A.2)**:
   $$K_{\text{AUSF}} = \text{HMAC-SHA-256}\big(CK \parallel IK,\; \text{0x6A} \parallel \text{SNN} \parallel L_{\text{SNN}} \parallel (\text{SQN} \oplus \text{AK}) \parallel \text{0x0006}\big)$$
3. **Extended Authentication Response ($XRES^* / RES^*$, Annex A.4)**:
   $$XRES^* = \text{HMAC-SHA-256}\big(CK \parallel IK,\; \text{0x6B} \parallel \text{SNN} \parallel L_{\text{SNN}} \parallel \text{RAND} \parallel \text{0x0010} \parallel \text{RES} \parallel \text{0x0008}\big)_{[128..255]}$$
4. **Hash Expected Response ($HXRES^*$, Annex A.5)**:
   $$HXRES^* = \text{SHA-256}\big(\text{RAND} \parallel XRES^*\big)_{[128..255]}$$
5. **Security Anchor Key ($K_{\text{SEAF}}$, Annex A.6)**:
   $$K_{\text{SEAF}} = \text{HMAC-SHA-256}\big(K_{\text{AUSF}},\; \text{0x6C} \parallel \text{SNN} \parallel L_{\text{SNN}}\big)$$
6. **AMF Key ($K_{\text{AMF}}$, Annex A.7)**:
   $$K_{\text{AMF}} = \text{HMAC-SHA-256}\big(K_{\text{SEAF}},\; \text{0x6D} \parallel \text{SUPI}_{\text{ASCII}} \parallel \text{0x000F} \parallel \text{ABBA} \parallel \text{0x0002}\big)$$
7. **NAS Integrity & Encryption Keys ($K_{\text{NASint}}, K_{\text{NASenc}}$, Annex A.8)**:
   $$K_{\text{NASint}} = \text{HMAC-SHA-256}\big(K_{\text{AMF}},\; \text{0x69} \parallel \text{0x02} \parallel \text{0x0001} \parallel \text{0x02} \parallel \text{0x0001}\big)_{[128..255]}$$
8. **gNodeB Access Stratum Key ($K_{\text{gNB}}$, Annex A.9)**:
   $$K_{\text{gNB}} = \text{HMAC-SHA-256}\big(K_{\text{AMF}},\; \text{0x6E} \parallel \text{UL\_NAS\_COUNT} \parallel \text{0x0004} \parallel \text{0x01} \parallel \text{0x0001}\big)$$

### 3.2 Bit-for-Bit Cryptographic Audit Table

| Cryptographic Artifact | Length | Independently Derived Value (`audit_security.sh`) | Wire-Captured Value (`5g_sa_registration.pcap`) | Capture Location | Status |
|---|---|---|---|---|---|
| **`AUTN`** | 128-bit | `4f8cc04257d78000c6c535e8b2f24458` | `4f8cc04257d78000c6c535e8b2f24458` | Frame `1475` / `1480` | **EXACT MATCH** |
| **`XRES*` / `RES*`** | 128-bit | `7ecbaf29ee9744a930eca3d204796663` | `7ecbaf29ee9744a930eca3d204796663` | Frame `1475` / `1483` / `1485` | **EXACT MATCH** |
| **`HXRES*`** | 128-bit | `10cfd89cae99de41816d60e91399b387` | `10cfd89cae99de41816d60e91399b387` | Frame `1478` (`AUSF -> AMF`) | **EXACT MATCH** |
| **$K_{\text{AUSF}}$** | 256-bit | `d14520d74abc1c77eb114fd54ae8be316be4b71595e4bb8cb606ff04d23ab30e` | `d14520d74abc1c77eb114fd54ae8be316be4b71595e4bb8cb606ff04d23ab30e` | Frame `1475` (`UDM -> AUSF`) | **EXACT MATCH** |
| **$K_{\text{SEAF}}$** | 256-bit | `ccae3b39def95c28ad8e57e22b21be652f77a522fd33f999bd1aacd909fd21ca` | `ccae3b39def95c28ad8e57e22b21be652f77a522fd33f999bd1aacd909fd21ca` | Frame `1504` (`AUSF -> AMF`) | **EXACT MATCH** |
| **$K_{\text{AMF}}$** | 256-bit | `3ce78c751132d1dddd886ad84d9a65407b6a7e1774406613fd1ddd87bca436c0` | *(Internal to UE & AMF)* | Derived in AMF & UE | **VERIFIED** |
| **$K_{\text{NASint}}$** | 128-bit | `3b506721c745dc2fcba8fe5688c812d0` | *(Internal to UE & AMF)* | Verified via NAS-MACs | **VERIFIED** |
| **$K_{\text{gNB}}$** | 256-bit | `760bb5a411e8586ad3a3f7bc91bad4fc4eef5bbc004d6af8286b7b8bd7ff6969` | `760bb5a411e8586ad3a3f7bc91bad4fc4eef5bbc004d6af8286b7b8bd7ff6969` | Frame `1612` (`NGAP SecurityKey`) | **EXACT MATCH** |

---

## 4. NAS Integrity (`128-5G-IA2` AES-128-CMAC) & Anti-Bidding-Down Audit

Under 3GPP TS 33.501 Annex D.3.2, `128-5G-IA2` computes a 32-bit Message Authentication Code (`NAS-MAC`) using **AES-128-CMAC** (RFC 4493) with key $K_{\text{NASint}}$ over an 8-byte header prepended to the NAS message (starting from the 1-byte NAS Sequence Number):

$$M = \underbrace{\text{COUNT}_{32\text{b}}}_{4\text{ bytes}} \parallel \underbrace{\big(\text{BEARER}_{5\text{b}} \parallel \text{DIRECTION}_{1\text{b}} \parallel 0^{26}\big)}_{4\text{ bytes}} \parallel \text{SEQ\_NO}_{8\text{b}} \parallel \text{PLAIN\_NAS\_PDU}$$

### 4.1 Frame 1506 (`Security Mode Command` — Downlink NAS-MAC Verification)
* **Parameters**: `COUNT = 0x00000000`, `BEARER = 0x01`, `DIRECTION = 1` (Downlink $\rightarrow$ byte 4 = `0x0c`), `SEQ_NO = 0x00`.
* **Payload**: `007e005d020304f0f0f0f0e1360102` (includes `Selected Algorithms: 5G-EA0 / 128-5G-IA2` and `Replayed UE Security Capabilities: f0f0f0f0`).
* **Computed AES-128-CMAC[0..31]**: **`0x9e8ddfbd`**
* **Captured `nas_5gs.msg_auth_code` (Frame 1506)**: **`0x9e8ddfbd`** (**100% Bit-Exact Match**)

### 4.2 Frame 1509 (`Security Mode Complete` — Uplink NAS-MAC Verification)
* **Parameters**: `COUNT = 0x00000000`, `BEARER = 0x01`, `DIRECTION = 0` (Uplink $\rightarrow$ byte 4 = `0x08`), `SEQ_NO = 0x00`.
* **Computed AES-128-CMAC[0..31]**: **`0xc21ea176`**
* **Captured `nas_5gs.msg_auth_code` (Frame 1509)**: **`0xc21ea176`** (**100% Bit-Exact Match**)

---

## 5. Identity Privacy & Negative Authentication Audit

1. **Identity Concealment & Pseudonymity**:
   * In Frame `1336` (`Registration Request`), the UE sends Mobile Identity Type `1` (**SUCI**: `suci-0-999-70-0000-0-0-0000000001`).
   * Upon `Registration Accept` (Frame `1612`), the AMF allocates a temporary **5G-GUTI** (`5G-TMSI = 0xc000007a`).
   * In subsequent reconnects and cell reselections (`Service Request`, Phase 6 Frame `582`), only the **5G-S-TMSI** is transmitted over the air—never the permanent SUPI/IMSI.
2. **Rogue Subscriber Rejection (`Nausf_UEAuthentication`)**:
   * Submitting an unprovisioned SUCI (`suci-0-999-70-0000-0-0-9999999999`) to the AUSF authentication endpoint (`POST /nausf-auth/v1/ue-authentications`) is immediately rejected by UDR/UDM/AUSF with **HTTP 404 (`USER_NOT_FOUND`)**, preventing unauthorized network attachment.
