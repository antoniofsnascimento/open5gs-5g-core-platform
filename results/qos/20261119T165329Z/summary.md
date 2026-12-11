### Experiment A - TCP throughput without tc (Mbit/s)

| Session | Provisioned AMBR (UL / DL) | iperf3 pacing | Uplink | Downlink |
|---|---|---|---|---|
| internet (5QI 9) | 50 / 100 Mbit/s | none | 56.77 ± 0.37 (n=3) | 113.85 ± 0.79 (n=3) |
| ims (5QI 7) | 1 / 1 Gbit/s | 200 Mbit/s | 198.51 ± 0.05 (n=3) | 201.65 ± 0.01 (n=3) |

### Experiment B - downlink bottleneck under bulk TCP load on the internet session

| Scheduler | Session | Ping RTT avg (ms) | Ping loss (%) | UDP jitter (ms) | UDP loss (%) | Bulk TCP (Mbit/s) |
|---|---|---|---|---|---|---|
| fifo | internet (5QI 9) | 57.86 ± 13.92 (n=3) | 0.00 ± 0.00 (n=3) | 10.13 ± 1.07 (n=3) | 0.00 ± 0.00 (n=3) | 18.56 ± 0.03 (n=3) |
| fifo | ims (5QI 7) | 58.34 ± 14.72 (n=3) | 0.00 ± 0.00 (n=3) | 10.08 ± 1.02 (n=3) | 0.00 ± 0.00 (n=3) | - |
| priority | internet (5QI 9) | 65.33 ± 14.88 (n=3) | 0.00 ± 0.00 (n=3) | 10.29 ± 1.35 (n=3) | 0.00 ± 0.00 (n=3) | 18.76 ± 0.10 (n=3) |
| priority | ims (5QI 7) | 1.39 ± 0.07 (n=3) | 0.00 ± 0.00 (n=3) | 0.32 ± 0.02 (n=3) | 0.00 ± 0.00 (n=3) | - |

