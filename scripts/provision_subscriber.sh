#!/usr/bin/env bash
# Provision subscriber in MongoDB for Open5GS 5G SA Core with Differentiated 5QI QoS Profiles
# Both sessions use Non-GBR 5QIs: TS 23.501 clause 5.7.2.7 requires the subscribed
# default 5QI to be Non-GBR, so 5QI 7 (voice, non-GBR) is used instead of 5QI 1 (GBR).

set -euo pipefail

IMSI="${1:-999700000000001}"
KEY="${2:-465B5CE8B199B49FAA5F0A2EE238A6BC}"
OPC="${3:-E8ED289DEBA952E4283B54E88E6183CA}"
AMF="${4:-8000}"
SST="${5:-1}"
DNN_DEFAULT="${6:-internet}"
DNN_PRIORITY="${7:-ims}"

echo "Provisioning subscriber in Open5GS Core MongoDB..."
echo "  IMSI:         $IMSI"
echo "  K:            $KEY"
echo "  OPc:          $OPC"
echo "  AMF:          $AMF"
echo "  SST:          $SST"
echo "  Session 1:    $DNN_DEFAULT (5QI 9 Best-Effort, ARP Prio 8, AMBR 100M DL / 50M UL)"
echo "  Session 2:    $DNN_PRIORITY (5QI 7 Voice / Live Video, Non-GBR, ARP Prio 1, AMBR 1G DL / 1G UL)"

docker exec -i mongodb mongosh open5gs --quiet --eval "
db.subscribers.updateOne(
  { imsi: '$IMSI' },
  {
    \$set: {
      imsi: '$IMSI',
      schema_version: 1,
      subscribed_rau_tau_timer: 12,
      network_access_mode: 0,
      subscriber_status: 0,
      access_restriction_data: 32,
      slice: [
        {
          sst: $SST,
          default_indicator: true,
          session: [
            {
              name: '$DNN_DEFAULT',
              type: 1,
              pcc_rule: [],
              ambr: {
                uplink: { value: 50, unit: 2 },
                downlink: { value: 100, unit: 2 }
              },
              qos: {
                index: 9,
                arp: {
                  priority_level: 8,
                  pre_emption_capability: 1,
                  pre_emption_vulnerability: 2
                }
              }
            },
            {
              name: '$DNN_PRIORITY',
              type: 1,
              pcc_rule: [],
              ambr: {
                uplink: { value: 1, unit: 3 },
                downlink: { value: 1, unit: 3 }
              },
              qos: {
                index: 7,
                arp: {
                  priority_level: 1,
                  pre_emption_capability: 2,
                  pre_emption_vulnerability: 1
                }
              }
            }
          ]
        }
      ],
      'security.k': '$KEY',
      'security.amf': '$AMF',
      'security.op': null,
      'security.opc': '$OPC',
      ambr: {
        uplink: { value: 1, unit: 3 },
        downlink: { value: 1, unit: 3 }
      }
    },
    \$setOnInsert: {
      'security.sqn': Long('0')
    }
  },
  { upsert: true }
);
"

echo "Subscriber $IMSI provisioned with differentiated 5QI 9 and 5QI 7 profiles."
