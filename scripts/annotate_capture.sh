#!/usr/bin/env bash
# Builds the annotated pcapng deliverable from the raw registration capture.
# Classic .pcap cannot hold packet comments, so the comments are written to a
# separate pcapng file and the raw capture stays untouched.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURES_DIR="$(cd "${SCRIPT_DIR}/../captures" && pwd)"
SOURCE_PCAP="${1:-5g_sa_registration.pcap}"
ANNOTATED_PCAPNG="${2:-5g_sa_registration_annotated.pcapng}"

# Frame numbers refer to captures/5g_sa_registration.pcap; they must be revised
# if that capture is ever recorded again.
FRAME_COMMENTS=(
    "919|N2 NG Setup Request: gNB ID 0x00000001 (32 bits), TAC 1, PLMN 999-70, SST 1"
    "921|N2 NG Setup Response: AMF open5gs-amf0, GUAMI 999-70 region 2 set 1 pointer 0, relative capacity 255"
    "1336|N1 Registration Request (initial) in NGAP InitialUEMessage: SUCI with null protection scheme, MSIN 0000000001 visible in clear"
    "1472|SBI UDR -> UDM (h2c, no TLS): authentication subscription with K and OPc in cleartext"
    "1475|SBI UDM -> AUSF: 5G HE AV (RAND, AUTN, XRES*, KAUSF)"
    "1478|SBI AUSF -> AMF: 5G SE AV with HXRES* only; XRES* stays in the home network"
    "1480|N1 Authentication Request: ngKSI 3, ABBA 0x0000, RAND and AUTN"
    "1483|N1 Authentication Response: RES* computed by the UE (Milenage + KDF)"
    "1485|SBI AMF -> AUSF: RES* forwarded for home network confirmation"
    "1504|SBI AUSF -> AMF: authentication result SUCCESS, KSEAF and SUPI"
    "1506|N1 Security Mode Command: 5G-EA0 (null ciphering) + 128-5G-IA2, replayed UE security capabilities, MAC 0x9e8ddfbd"
    "1509|N1 Security Mode Complete: header says ciphered but EA0 is null; IMEISV 4370816125816151, MAC 0xc21ea176"
    "1612|N2 Initial Context Setup Request: KgNB + N1 Registration Accept (5G-TMSI 0xc0000725). Needs nas-5gs.null_decipher to decode"
    "1613|N2 Initial Context Setup Response"
    "1621|N1 Registration Complete + UL NAS Transport with PDU Session Establishment Request (DNN internet)"
    "1625|SBI AMF -> SMF: Nsmf_PDUSession_CreateSMContext"
    "1663|N4 PFCP Session Establishment Request: PDRs/FARs/QER for UE 10.45.0.5, UPF asked to choose the N3 TEID"
    "1664|N4 PFCP Session Establishment Response: UPF N3 F-TEID 10.5.0.40 / 0x0000c17f"
    "1685|N2 PDU Session Resource Setup Request + N1 PDU Session Establishment Accept: QFI 1, 5QI 9, UL tunnel 10.5.0.40 / 0x0000c17f"
    "1689|N2 PDU Session Resource Setup Response: DL tunnel 10.5.0.100 / 0x00000001"
    "1694|N4 PFCP Session Modification Request: downlink FAR now points to gNB 10.5.0.100 / 0x00000001"
    "1720|N3 GTP-U uplink: TEID 0x0000c17f, inner ICMP echo request 10.45.0.5 -> 10.45.0.1"
    "1721|N3 GTP-U downlink: TEID 0x00000001, inner ICMP echo reply 10.45.0.1 -> 10.45.0.5"
)

main() {
    local source_path="${CAPTURES_DIR}/${SOURCE_PCAP}"
    if [ ! -f "${source_path}" ]; then
        echo "Capture not found: ${source_path}" >&2
        exit 1
    fi

    local comment_args=()
    local entry
    for entry in "${FRAME_COMMENTS[@]}"; do
        comment_args+=("-a" "${entry%%|*}:${entry#*|}")
    done

    run_editcap "${comment_args[@]}" -F pcapng "${SOURCE_PCAP}" "${ANNOTATED_PCAPNG}"
    echo "Annotated ${#FRAME_COMMENTS[@]} frames -> captures/${ANNOTATED_PCAPNG}"
}

# Prefer a local Wireshark installation and fall back to the netshoot container.
run_editcap() {
    local local_editcap
    local_editcap="$(command -v editcap || true)"
    if [ -z "${local_editcap}" ] && [ -x /Applications/Wireshark.app/Contents/MacOS/editcap ]; then
        local_editcap=/Applications/Wireshark.app/Contents/MacOS/editcap
    fi

    if [ -n "${local_editcap}" ]; then
        (cd "${CAPTURES_DIR}" && "${local_editcap}" "$@")
    else
        docker run --rm -v "${CAPTURES_DIR}:/captures" -w /captures nicolaka/netshoot editcap "$@"
    fi
}

main
