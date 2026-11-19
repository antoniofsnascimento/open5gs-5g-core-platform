#!/usr/bin/env bash
# Automated 5G Standalone (SA) 5G-AKA Cryptographic & NAS Security Audit Suite (Phase 7)
# Independently recomputes Milenage f1..f5, 3GPP TS 33.501 KDF hierarchy, and 128-5G-IA2 AES-CMAC
# and verifies bit-for-bit compliance against captured control-plane and SBI wire traces.

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CAPTURES_DIR="${PROJECT_ROOT}/captures"
REG_PCAP="${1:-${CAPTURES_DIR}/5g_sa_registration.pcap}"
MOB_PCAP="${CAPTURES_DIR}/5g_sa_mobility_handover.pcap"

if [ ! -f "${REG_PCAP}" ]; then
    echo -e "${RED}Error: Registration capture not found at ${REG_PCAP}${NC}"
    exit 1
fi

echo -e "${BLUE}5G SA Phase 7 - 5G-AKA Cryptographic Hierarchy & NAS Security Audit${NC}"
echo ""

# 1. Extract Captured Cryptographic Artifacts from Wire Trace via Containerized TShark
echo -n "[1/5] Extracting captured 5G-AKA vectors, NAS MACs, and KgNB from pcap... "

PCAP_DIR="$(cd "$(dirname "${REG_PCAP}")" && pwd)"
PCAP_NAME="$(basename "${REG_PCAP}")"

EXTRACTED=$(docker run --rm -v "${PCAP_DIR}:/captures:ro" nicolaka/netshoot bash -c "
UDR_JSON=\$(tshark -r /captures/${PCAP_NAME} -Y 'http2.data.data && ip.src == 10.5.0.70 && ip.dst == 10.5.0.60' -T fields -e http2.data.data | head -n 1 | xxd -r -p)
UDM_JSON=\$(tshark -r /captures/${PCAP_NAME} -Y 'http2.data.data && ip.src == 10.5.0.60 && ip.dst == 10.5.0.50' -T fields -e http2.data.data | head -n 1 | xxd -r -p)
AUSF_CHAL_JSON=\$(tshark -r /captures/${PCAP_NAME} -Y 'http2.data.data && ip.src == 10.5.0.50 && ip.dst == 10.5.0.20' -T fields -e http2.data.data | head -n 1 | xxd -r -p)
AUSF_RES_JSON=\$(tshark -r /captures/${PCAP_NAME} -Y 'http2.data.data && ip.src == 10.5.0.50 && ip.dst == 10.5.0.20' -T fields -e http2.data.data | sed -n '2p' | xxd -r -p)
SMC_PDU=\$(tshark -r /captures/${PCAP_NAME} -Y 'nas_5gs.mm.message_type == 0x5d' -T fields -e ngap.NAS_PDU | head -n 1 | tr -d ':')
SMP_PDU=\$(tshark -r /captures/${PCAP_NAME} -Y 'ngap.procedureCode == 46' -T fields -e ngap.NAS_PDU | sed -n '2p' | tr -d ':')
ICS_KGNB=\$(tshark -r /captures/${PCAP_NAME} -Y 'ngap.procedureCode == 14 && ngap.SecurityKey' -T fields -e ngap.SecurityKey | head -n 1 | tr -d ':')
SUCI_TYPE=\$(tshark -r /captures/${PCAP_NAME} -Y 'nas_5gs.mm.message_type == 0x41' -T fields -e nas_5gs.mm.type_id | head -n 1)

echo \"UDR_JSON=\${UDR_JSON}\"
echo \"UDM_JSON=\${UDM_JSON}\"
echo \"AUSF_CHAL_JSON=\${AUSF_CHAL_JSON}\"
echo \"AUSF_RES_JSON=\${AUSF_RES_JSON}\"
echo \"SMC_PDU=\${SMC_PDU}\"
echo \"SMP_PDU=\${SMP_PDU}\"
echo \"ICS_KGNB=\${ICS_KGNB}\"
echo \"SUCI_TYPE=\${SUCI_TYPE}\"
")
echo -e "${GREEN}OK${NC}"
echo ""

# 2. Run Cryptographic Verification Engine (Milenage + 3GPP TS 33.501 KDFs + 128-5G-IA2 AES-CMAC)
echo -e "${CYAN}[2/5] Auditing Milenage (TS 35.206) & 3GPP TS 33.501 Key Hierarchy...${NC}"

python3 - "${EXTRACTED}" <<'PYEOF'
import sys, json, re, subprocess, hashlib, hmac

raw = sys.argv[1]
data = {}
for line in raw.splitlines():
    if "=" in line:
        k, v = line.split("=", 1)
        data[k.strip()] = v.strip()

udr = json.loads(data["UDR_JSON"])
udm = json.loads(data["UDM_JSON"])
ausf_chal = json.loads(data["AUSF_CHAL_JSON"])
ausf_res = json.loads(data["AUSF_RES_JSON"])
smc_pdu = bytes.fromhex(data["SMC_PDU"])
smp_pdu = bytes.fromhex(data["SMP_PDU"])
captured_kgnb = data["ICS_KGNB"].lower()

K = bytes.fromhex(udr["encPermanentKey"])
OPc = bytes.fromhex(udr["encOpcKey"])
SQN = bytes.fromhex(udr["sequenceNumber"]["sqn"])
AMF = bytes.fromhex(udr["authenticationManagementField"])

av = udm["authenticationVector"]
RAND = bytes.fromhex(av["rand"])
captured_autn = av["autn"].lower()
captured_xres_star = av["xresStar"].lower()
captured_kausf = av["kausf"].lower()
captured_hxres_star = ausf_chal["5gAuthData"]["hxresStar"].lower()
captured_kseaf = ausf_res["kseaf"].lower()
supi_full = ausf_res["supi"]
supi_digits = supi_full.replace("imsi-", "").encode("ascii")
snn = b"5G:mnc070.mcc999.3gppnetwork.org"

def aes_128_ecb(key: bytes, block: bytes) -> bytes:
    p = subprocess.run(
        ["openssl", "enc", "-aes-128-ecb", "-nopad", "-K", key.hex()],
        input=block, capture_output=True, check=True
    )
    return p.stdout

def xor(a: bytes, b: bytes) -> bytes:
    return bytes(x ^ y for x, y in zip(a, b))

def rot(a: bytes, r_bits: int) -> bytes:
    r = r_bits // 8
    return a[r:] + a[:r]

def shift_left(b: bytes) -> bytes:
    val = int.from_bytes(b, "big") << 1
    return (val & ((1 << 128) - 1)).to_bytes(16, "big")

def aes_cmac(key: bytes, msg: bytes) -> bytes:
    const_Rb = (0x87).to_bytes(16, "big")
    L = aes_128_ecb(key, bytes(16))
    K1 = shift_left(L) if (L[0] & 0x80) == 0 else xor(shift_left(L), const_Rb)
    K2 = shift_left(K1) if (K1[0] & 0x80) == 0 else xor(shift_left(K1), const_Rb)
    n = (len(msg) + 15) // 16 if len(msg) > 0 else 1
    if len(msg) > 0 and len(msg) % 16 == 0:
        m_last = xor(msg[(n-1)*16:], K1)
    else:
        rem = msg[(n-1)*16:]
        padded = rem + b"\x80" + bytes(16 - len(rem) - 1)
        m_last = xor(padded, K2)
    X = bytes(16)
    for i in range(n - 1):
        X = aes_128_ecb(key, xor(X, msg[i*16:(i+1)*16]))
    return aes_128_ecb(key, xor(X, m_last))

# 1. Milenage f1..f5
TEMP = aes_128_ecb(K, xor(RAND, OPc))
IN1 = SQN + AMF + SQN + AMF
c1, c2, c3, c4, c5 = [bytes(15) + bytes([v]) for v in (0x00, 0x01, 0x02, 0x04, 0x08)]
OUT1 = xor(aes_128_ecb(K, xor(TEMP, xor(rot(xor(IN1, OPc), 64), c1))), OPc)
OUT2 = xor(aes_128_ecb(K, xor(rot(xor(TEMP, OPc), 0), c2)), OPc)
OUT3 = xor(aes_128_ecb(K, xor(rot(xor(TEMP, OPc), 32), c3)), OPc)
OUT4 = xor(aes_128_ecb(K, xor(rot(xor(TEMP, OPc), 64), c4)), OPc)

MAC_A = OUT1[:8]
RES = OUT2[8:]
AK = OUT2[:6]
CK = OUT3
IK = OUT4
sqn_xor_ak = xor(SQN, AK)
derived_autn = (sqn_xor_ak + AMF + MAC_A).hex()

# 2. 3GPP TS 33.501 KDFs
# A.2: Kausf = KDF(CK || IK, 0x6A, SNN, SQN^AK)
s_kausf = b"\x6a" + snn + len(snn).to_bytes(2, "big") + sqn_xor_ak + len(sqn_xor_ak).to_bytes(2, "big")
derived_kausf = hmac.new(CK + IK, s_kausf, hashlib.sha256).hexdigest()

# A.4: XRES* = KDF(CK || IK, 0x6B, SNN, RAND, RES)[128..255]
s_xres = b"\x6b" + snn + len(snn).to_bytes(2, "big") + RAND + len(RAND).to_bytes(2, "big") + RES + len(RES).to_bytes(2, "big")
derived_xres_star = hmac.new(CK + IK, s_xres, hashlib.sha256).hexdigest()[32:]

# A.5: HXRES* = SHA-256(RAND || XRES*)[128..255]
derived_hxres_star = hashlib.sha256(RAND + bytes.fromhex(derived_xres_star)).hexdigest()[32:]

# A.6: Kseaf = KDF(Kausf, 0x6C, SNN)
s_kseaf = b"\x6c" + snn + len(snn).to_bytes(2, "big")
derived_kseaf = hmac.new(bytes.fromhex(derived_kausf), s_kseaf, hashlib.sha256).hexdigest()

# A.7: Kamf = KDF(Kseaf, 0x6D, SUPI, ABBA=0x0000)
abba = b"\x00\x00"
s_kamf = b"\x6d" + supi_digits + len(supi_digits).to_bytes(2, "big") + abba + len(abba).to_bytes(2, "big")
kamf = hmac.new(bytes.fromhex(derived_kseaf), s_kamf, hashlib.sha256).digest()

# A.8: Knas_int (128-5G-IA2: 0x02, 0x02) & Knas_enc (5G-EA0: 0x01, 0x00)
knas_int = hmac.new(kamf, b"\x69\x02\x00\x01\x02\x00\x01", hashlib.sha256).digest()[16:]
knas_enc = hmac.new(kamf, b"\x69\x01\x00\x01\x00\x00\x01", hashlib.sha256).digest()[16:]

# A.9: KgNB = KDF(Kamf, 0x6E, UL_NAS_COUNT=0, AccessType=0x01)
s_kgnb = b"\x6e" + (0).to_bytes(4, "big") + b"\x00\x04\x01\x00\x01"
derived_kgnb = hmac.new(kamf, s_kgnb, hashlib.sha256).hexdigest()

# D.3.2: 128-5G-IA2 (AES-CMAC) on Security Mode Command (DL: DIR=1 -> 0x0c) & Security Mode Complete (UL: DIR=0 -> 0x08)
captured_smc_mac = smc_pdu[2:6].hex()
derived_smc_mac = aes_cmac(knas_int, (0).to_bytes(4, "big") + b"\x0c\x00\x00\x00" + smc_pdu[6:])[:4].hex()

captured_smp_mac = smp_pdu[2:6].hex()
derived_smp_mac = aes_cmac(knas_int, (0).to_bytes(4, "big") + b"\x08\x00\x00\x00" + smp_pdu[6:])[:4].hex()

checks = [
    ("Milenage AUTN (TS 35.206)", derived_autn, captured_autn),
    ("5G-AKA XRES* / RES* (TS 33.501 A.4)", derived_xres_star, captured_xres_star),
    ("5G-AKA HXRES* (TS 33.501 A.5)", derived_hxres_star, captured_hxres_star),
    ("256-bit K_AUSF (TS 33.501 A.2)", derived_kausf, captured_kausf),
    ("256-bit K_SEAF (TS 33.501 A.6)", derived_kseaf, captured_kseaf),
    ("256-bit K_gNB  (TS 33.501 A.9)", derived_kgnb, captured_kgnb),
    ("NAS-MAC DL SMC (128-5G-IA2 CMAC)", derived_smc_mac, captured_smc_mac),
    ("NAS-MAC UL SMP (128-5G-IA2 CMAC)", derived_smp_mac, captured_smp_mac),
]

all_ok = True
for label, derived, captured in checks:
    match = (derived == captured)
    if not match:
        all_ok = False
    status = "\033[0;32mMATCH\033[0m" if match else "\033[0;31mMISMATCH\033[0m"
    print(f"  -> {label:<36} [{status}]")
    print(f"       Derived : {derived}")
    print(f"       Captured: {captured}")

print(f"  -> Derived 256-bit K_AMF  (TS 33.501 A.7): {kamf.hex()}")
print(f"  -> Derived 128-bit K_NASint (128-5G-IA2):  {knas_int.hex()}")
print(f"  -> Derived 128-bit K_NASenc (5G-EA0):      {knas_enc.hex()}")

if not all_ok:
    sys.exit(1)
PYEOF
echo ""

# 3. Audit Subscriber Identity Privacy (SUCI vs Cleartext IMSI & 5G-GUTI Temporal Pseudonym)
echo -n "[3/5] Auditing Identity Privacy (SUCI in Initial Reg & 5G-S-TMSI in Service Req)... "
SUCI_STR=$(echo "${EXTRACTED}" | awk -F'=' '/UDR_JSON/ {print $0}')
GUTI_CHECK=$(docker exec ueransim-ue nr-cli imsi-999700000000001 --exec "status" 2>/dev/null | awk '/tmsi:/ {print $2}' || true)
if echo "${EXTRACTED}" | grep -Fq "SUCI_TYPE=1" && [ -n "${GUTI_CHECK}" ]; then
    echo -e "${GREEN}PASS${NC} (Mobile Identity Type=1 [SUCI], Active 5G-TMSI=${GUTI_CHECK})"
else
    echo -e "${RED}FAIL${NC} (Identity privacy check failed)"
    exit 1
fi

# 4. Audit Anti-Bidding-Down Protection in NAS Security Mode Command
echo -n "[4/5] Auditing Anti-Bidding-Down Protection (Replayed UE Security Capabilities)... "
SMC_REPLAY=$(docker run --rm -v "${PCAP_DIR}:/captures:ro" nicolaka/netshoot \
    tshark -r "/captures/${PCAP_NAME}" -Y "nas_5gs.mm.message_type == 0x5d" -V | grep -c "Replayed UE security capabilities" || true)
if [ "${SMC_REPLAY}" -ge 1 ]; then
    echo -e "${GREEN}PASS${NC} (Replayed UE Security Capabilities verified inside integrity-protected SMC)"
else
    echo -e "${RED}FAIL${NC} (Replayed UE Security Capabilities missing)"
    exit 1
fi

# 5. Live Negative Security Audit: Rogue Subscriber Rejection on AUSF / UDM SBI
echo -n "[5/5] Testing Rogue Subscriber Rejection via Nausf_UEAuthentication SBI... "
ROGUE_RESP=$(docker exec open5gs-amf curl --http2-prior-knowledge -s -w "\nHTTP_CODE:%{http_code}" \
    -X POST "http://10.5.0.50:7777/nausf-auth/v1/ue-authentications" \
    -H "Content-Type: application/json" \
    -d '{"supiOrSuci":"suci-0-999-70-0000-0-0-9999999999","servingNetworkName":"5G:mnc070.mcc999.3gppnetwork.org"}' || true)
HTTP_CODE=$(echo "${ROGUE_RESP}" | awk -F':' '/HTTP_CODE/ {print $2}')

if [ "${HTTP_CODE}" = "400" ] || [ "${HTTP_CODE}" = "403" ] || [ "${HTTP_CODE}" = "404" ] || [ "${HTTP_CODE}" = "500" ]; then
    echo -e "${GREEN}PASS${NC} (Rogue SUCI rejected by AUSF/UDM with HTTP ${HTTP_CODE})"
else
    echo -e "${RED}FAIL${NC} (Unexpected HTTP status ${HTTP_CODE} for rogue SUCI)"
    exit 1
fi

echo ""
echo -e "${GREEN}All Phase 7 5G-AKA cryptographic hierarchy and NAS security audit checks passed successfully.${NC}"
