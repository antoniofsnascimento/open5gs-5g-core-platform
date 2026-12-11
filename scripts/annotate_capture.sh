#!/usr/bin/env bash
# Builds the annotated pcapng deliverables from the raw captures.
# Classic .pcap cannot hold packet comments, so the comments are written to a
# separate pcapng file and the raw capture stays untouched.
#
# Usage: annotate_capture.sh [registration|handover]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURES_DIR="$(cd "${SCRIPT_DIR}/../captures" && pwd)"
CAPTURE_SET="${1:-registration}"

# Frame numbers refer to captures/5g_sa_registration.pcap; they must be revised
# if that capture is ever recorded again.
REGISTRATION_COMMENTS=(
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

# Frame numbers refer to captures/5g_sa_handover.pcap (scripts/verify_handover.sh --capture).
HANDOVER_COMMENTS=(
    "73|N2 NG Setup Request from gNodeB A: gNB ID 000101 (24 bits), N2/N3 address 10.5.0.120, TAC 1, PLMN 999-70"
    "81|N2 NG Setup Request from gNodeB B: gNB ID 000102, N2/N3 address 10.5.0.121, same AMF and tracking area"
    "109|N1 Registration Request of imsi-999700000000002 through gNodeB A (5G-AKA and Security Mode follow)"
    "278|N2 PDU Session Resource Setup Request: UL tunnel to the UPF 10.5.0.40 / TEID 0x0000cbd5, 5QI 9"
    "281|N2 PDU Session Resource Setup Response: DL tunnel gNodeB A 10.5.0.120 / TEID 0x00000001"
    "381|N3 GTP-U before the handover: probe from UE 10.45.0.8 carried by gNodeB A (10.5.0.120)"
    "391|XN HANDOVER - N2 Path Switch Request from target gNodeB B: the UE already moved over Xn; new DL tunnel 10.5.0.121 / 0x00000001"
    "395|N4 PFCP Session Modification Request: SMF points the downlink FAR to gNodeB B (outer header 10.5.0.121)"
    "402|N2 Path Switch Request Acknowledge: AMF confirms the switch; AMF-UE-NGAP-ID 9 and the PDU session are kept"
    "403|N3 GTP-U after the Xn handover: same UE IP and UL TEID, now through gNodeB B (10.5.0.121)"
    "732|N2 HANDOVER - Handover Required from source gNodeB B: target gNB 000102 -> 000101, cause handover-desirable-for-radio-reason"
    "740|N2 Handover Request from AMF to target gNodeB A: UE security context and PDU session (UL TEID 0x0000cbd5) prepared in advance"
    "741|N2 Handover Request Acknowledge: target gNodeB A allocates DL tunnel 10.5.0.120 / TEID 0x00000002"
    "748|N2 Handover Command to source gNodeB B: the UE is told to move to gNodeB A"
    "749|N3 GTP-U uplink already through the target gNodeB A; downlink still reaches the source until the path is switched"
    "755|N2 Handover Notify from gNodeB A: the UE arrived in the target cell"
    "759|N4 PFCP Session Modification Request: downlink FAR switched to gNodeB A (outer header 10.5.0.120 / 0x00000002)"
    "766|N3 GTP-U downlink now through gNodeB A with TEID 0x00000002: no probe lost during the handover"
    "772|N2 UE Context Release Command to source gNodeB B, cause successful-handover: resources of the old cell freed"
    "1088|N2 UE Context Release after deregistration: end of the test"
)

main() {
    local SOURCE_PCAP ANNOTATED_PCAPNG
    local -a FRAME_COMMENTS
    case "${CAPTURE_SET}" in
        registration)
            SOURCE_PCAP="5g_sa_registration.pcap"
            ANNOTATED_PCAPNG="5g_sa_registration_annotated.pcapng"
            FRAME_COMMENTS=("${REGISTRATION_COMMENTS[@]}")
            ;;
        handover)
            SOURCE_PCAP="5g_sa_handover.pcap"
            ANNOTATED_PCAPNG="5g_sa_handover_annotated.pcapng"
            FRAME_COMMENTS=("${HANDOVER_COMMENTS[@]}")
            ;;
        *)
            echo "Usage: $0 [registration|handover]" >&2
            exit 1
            ;;
    esac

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
