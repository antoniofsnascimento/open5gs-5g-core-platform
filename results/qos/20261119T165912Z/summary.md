### Experiment A - TCP throughput without tc (Mbit/s)

| Session | Provisioned AMBR (UL / DL) | iperf3 pacing | Uplink | Downlink |
|---|---|---|---|---|
| internet (5QI 9) | 50 / 100 Mbit/s | none | 55.94 ± 0.72 (n=3) | 114.26 ± 2.23 (n=3) |
| ims (5QI 7) | 1 / 1 Gbit/s | 200 Mbit/s | 198.45 ± 0.04 (n=3) | 201.59 ± 0.05 (n=3) |

### Experiment B - downlink bottleneck under bulk TCP load on the internet session

| Scheduler | Session | Ping RTT avg (ms) | Ping loss (%) | UDP jitter (ms) | UDP loss (%) | Bulk TCP (Mbit/s) |
|---|---|---|---|---|---|---|
| fifo | internet (5QI 9) | 57.93 ± 17.47 (n=3) | 0.00 ± 0.00 (n=3) | 7.92 ± 3.18 (n=3) | 0.00 ± 0.00 (n=3) | 18.54 ± 0.11 (n=3) |
| fifo | ims (5QI 7) | 58.54 ± 17.03 (n=3) | 0.00 ± 0.00 (n=3) | 8.10 ± 3.04 (n=3) | 0.00 ± 0.00 (n=3) | - |
| priority | internet (5QI 9) | 58.02 ± 15.13 (n=3) | 0.00 ± 0.00 (n=3) | 9.86 ± 1.86 (n=3) | 0.00 ± 0.00 (n=3) | 18.71 ± 0.05 (n=3) |
| priority | ims (5QI 7) | 1.29 ± 0.07 (n=3) | 0.00 ± 0.00 (n=3) | 0.28 ± 0.05 (n=3) | 0.00 ± 0.00 (n=3) | - |

