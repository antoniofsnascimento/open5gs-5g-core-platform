#!/usr/bin/env bash
# Provision subscriber in MongoDB for Open5GS 5G SA Core

set -euo pipefail

IMSI="${1:-999700000000001}"
KEY="${2:-465B5CE8B199B49FAA5F0A2EE238A6BC}"
OPC="${3:-E8ED289DEBA952E4283B54E88E6183CA}"
AMF="${4:-8000}"
SST="${5:-1}"
DNN="${6:-internet}"

echo "Provisioning subscriber in Open5GS Core MongoDB..."
echo "  IMSI: $IMSI"
echo "  K:    $KEY"
echo "  OPc:  $OPC"
echo "  AMF:  $AMF"
echo "  SST:  $SST"
echo "  DNN:  $DNN"

docker exec -i mongodb mongosh open5gs --eval "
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
              name: '$DNN',
              type: 1,
              pcc_rule: [],
              ambr: {
                uplink: { value: 1, unit: 3 },
                downlink: { value: 1, unit: 3 }
              },
              qos: {
                index: 9,
                arp: {
                  priority_level: 8,
                  pre_emption_capability: 1,
                  pre_emption_vulnerability: 1
                }
              }
            }
          ]
        }
      ],
      security: {
        k: '$KEY',
        amf: '$AMF',
        op: null,
        opc: '$OPC',
        sqn: Long('0')
      },
      ambr: {
        uplink: { value: 1, unit: 3 },
        downlink: { value: 1, unit: 3 }
      }
    }
  },
  { upsert: true }
);
"

echo "Subscriber $IMSI provisioned successfully."
