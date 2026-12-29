# Results: 2026-12-29_1753-tuned

One-way latency in ns (half the round trip), 32-byte UDP payload. Ranges are the lowest and highest across runs. System state: `system.txt`.

| Rung | Runs | Median | 99th percentile | Max | Slow share |
| --- | --- | --- | --- | --- | --- |
| Linux kernel, program sleeping | 3 | 8,970–9,725 | 9,840–11,919 | 253,401–256,089 |  |
| Linux kernel, program spinning | 3 | 5,997–6,017 | 7,028–7,540 | 248,482–263,805 |  |
| Onload | 3 | 1,350–1,354 | 2,255–2,260 | 4,393–6,538 |  |
| ef_vi, Alternatives | 3 | 994–1,005 | 1,939–1,986 | 5,346–5,668 | 1.30%–1.41% |
| ef_vi, PIO | 3 | 1,018 | 1,767–1,772 | 3,634–8,814 | 1.46%–1.49% |
| ef_vi, DMA | 3 | 1,441–1,451 | 2,422–2,432 | 4,262–7,532 | 1.46%–1.49% |

## Every run

| Rung | Run | Min | Median | 99th percentile | Max | Slow share |
| --- | --- | --- | --- | --- | --- | --- |
| Linux kernel, program sleeping | 1 | 8,476 | 9,725 | 11,919 | 253,401 |  |
| Linux kernel, program sleeping | 2 | 8,382 | 8,970 | 9,840 | 253,821 |  |
| Linux kernel, program sleeping | 3 | 8,393 | 9,282 | 10,185 | 256,089 |  |
| Linux kernel, program spinning | 1 | 5,459 | 5,997 | 7,540 | 255,152 |  |
| Linux kernel, program spinning | 2 | 5,520 | 6,010 | 7,028 | 248,482 |  |
| Linux kernel, program spinning | 3 | 5,578 | 6,017 | 7,533 | 263,805 |  |
| Onload | 1 | 1,314 | 1,350 | 2,255 | 6,538 |  |
| Onload | 2 | 1,311 | 1,351 | 2,260 | 4,557 |  |
| Onload | 3 | 1,314 | 1,354 | 2,260 | 4,393 |  |
| ef_vi, Alternatives | 1 | 890 | 997 | 1,986 | 5,668 | 1.41% |
| ef_vi, Alternatives | 2 | 889 | 1,005 | 1,952 | 5,346 | 1.30% |
| ef_vi, Alternatives | 3 | 886 | 994 | 1,939 | 5,618 | 1.32% |
| ef_vi, PIO | 1 | 978 | 1,018 | 1,772 | 4,096 | 1.49% |
| ef_vi, PIO | 2 | 977 | 1,018 | 1,772 | 3,634 | 1.46% |
| ef_vi, PIO | 3 | 982 | 1,018 | 1,767 | 8,814 | 1.46% |
| ef_vi, DMA | 1 | 1,404 | 1,446 | 2,432 | 5,714 | 1.47% |
| ef_vi, DMA | 2 | 1,406 | 1,451 | 2,428 | 7,532 | 1.46% |
| ef_vi, DMA | 3 | 1,396 | 1,441 | 2,422 | 4,262 | 1.49% |

## irq_rates.txt

```
interrupts per second over 10 s (lines below 20/s hidden)
  LOC      376/s  per CPU: 280 96 0 0   Local timer interrupts
  128      128/s  per CPU: 0 128 0 0   PCI-MSI-0000:00:14.0 0-edge xhci_hcd
  CAL       28/s  per CPU: 14 13 1 0   Function call interrupts
  TLB       21/s  per CPU: 11 10 0 0   TLB shootdowns
```

## jitter.txt

```
clock 3.504 GHz, ran 10 s, threshold 1000 ns
stalls: 0 = 0 per second
SMIs during the run: 0
```
