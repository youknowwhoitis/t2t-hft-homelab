# Results: 2027-01-02_1233-screens-off

One-way latency in ns (half the round trip), 32-byte UDP payload. Ranges are the lowest and highest across runs. System state: `system.txt`.

| Rung | Runs | Median | 99th percentile | Max | Slow share |
| --- | --- | --- | --- | --- | --- |
| Linux kernel, program sleeping | 3 | 8,980–9,596 | 9,361–10,062 | 248,167–252,189 |  |
| Linux kernel, program spinning | 3 | 6,024–6,045 | 6,638–7,038 | 245,490–248,165 |  |
| Onload | 3 | 1,344–1,346 | 1,535–1,536 | 1,947–8,264 |  |
| ef_vi, Alternatives | 3 | 994–995 | 1,187–1,188 | 1,546–8,449 | 0.00% |
| ef_vi, PIO | 3 | 1,015–1,017 | 1,190–1,194 | 1,575–8,986 | 0.00% |
| ef_vi, DMA | 3 | 1,448–1,450 | 1,547–1,552 | 2,001–8,740 | 0.00% |

## Every run

| Rung | Run | Min | Median | 99th percentile | Max | Slow share |
| --- | --- | --- | --- | --- | --- | --- |
| Linux kernel, program sleeping | 1 | 7,970 | 9,596 | 10,062 | 249,469 |  |
| Linux kernel, program sleeping | 2 | 8,399 | 8,980 | 9,361 | 248,167 |  |
| Linux kernel, program sleeping | 3 | 8,400 | 9,256 | 9,614 | 252,189 |  |
| Linux kernel, program spinning | 1 | 5,579 | 6,042 | 7,038 | 245,490 |  |
| Linux kernel, program spinning | 2 | 5,526 | 6,024 | 7,036 | 248,165 |  |
| Linux kernel, program spinning | 3 | 5,668 | 6,045 | 6,638 | 245,976 |  |
| Onload | 1 | 1,308 | 1,344 | 1,535 | 8,264 |  |
| Onload | 2 | 1,308 | 1,345 | 1,535 | 1,947 |  |
| Onload | 3 | 1,308 | 1,346 | 1,536 | 7,770 |  |
| ef_vi, Alternatives | 1 | 884 | 994 | 1,188 | 1,546 | 0.00% |
| ef_vi, Alternatives | 2 | 882 | 994 | 1,187 | 8,449 | 0.00% |
| ef_vi, Alternatives | 3 | 882 | 995 | 1,187 | 1,569 | 0.00% |
| ef_vi, PIO | 1 | 978 | 1,017 | 1,192 | 8,986 | 0.00% |
| ef_vi, PIO | 2 | 980 | 1,015 | 1,190 | 1,575 | 0.00% |
| ef_vi, PIO | 3 | 976 | 1,016 | 1,194 | 7,860 | 0.00% |
| ef_vi, DMA | 1 | 1,403 | 1,448 | 1,552 | 2,001 | 0.00% |
| ef_vi, DMA | 2 | 1,400 | 1,450 | 1,548 | 8,740 | 0.00% |
| ef_vi, DMA | 3 | 1,404 | 1,450 | 1,547 | 2,042 | 0.00% |

## irq_rates.txt

```
interrupts per second over 10 s (lines below 20/s hidden)
  LOC      333/s  per CPU: 273 60 0 0   Local timer interrupts
  129      116/s  per CPU: 116 0 0 0   PCI-MSI-0000:00:14.0 0-edge xhci_hcd
```

## jitter.txt

```
clock 3.504 GHz, ran 10 s, threshold 1000 ns
stalls: 6 = 1 per second
length: 1-2 us 0, 2-5 us 5, 5-10 us 0, over 10 us 1
length: median 3.16 us, longest 336.07 us
commonest spacing between stalls (us: count):  3: 1  461: 1  465: 1  498: 1  580: 1
SMIs during the run: 0
```
