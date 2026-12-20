# Pi XIP performance: 3Bh/03h and I-cache on/off

## Method

The comparison used the same Zynq-7020 bitstream and the same 2,004-byte
benchmark image. Only the boot RAM XIP-mode word at `0x00000FFC` changed:

- `0` selected 03h single-lane Read Data;
- `1` selected 3Bh Fast Read Dual Output.

The bootloader applied the selected value to QSPI `XIP_MODE[0]` before enabling
the instruction cache. No FPGA rebuild or application image change was used
between runs.

The benchmark enables DWT `CYCCNT` at `Reset_Handler` entry, before the `.data`
copy, and reports two counts at 20 MHz:

- `BENCH_CALC_CYCLES`: around `calculate_pi_digits()`;
- `BENCH_TOTAL_CYCLES`: from `Reset_Handler` through the final Pi UART newline.

Both modes produced identical counter values on three consecutive runs.

## Results

| Measurement | 03h single | 3Bh dual | 3Bh improvement |
|---|---:|---:|---:|
| Pi calculation | 54,835,894 cycles (2.74179 s) | 54,489,366 cycles (2.72447 s) | 346,528 cycles saved (17.33 ms), 1.00636x |
| Total application | 62,740,172 cycles (3.13701 s) | 62,149,036 cycles (3.10745 s) | 591,136 cycles saved (29.56 ms), 1.00951x |

Latency reduction is 0.632% for the calculation and 0.942% for total
application execution.

## Instruction cache comparison

I-cache control is independent of the XIP mode. The bootloader applies the
boot-RAM word at `0x00000FF8` to `CCR.IC`; `1` enables the cache and `0`
bypasses it. Hardware DAP readback with the disabled setting confirmed
`CCR = 0x00000200`, so bit 17 (`IC`) was clear.

The comparison used the same 20 MHz Zynq-7020 bitstream and the same
wrap-aware benchmark image. The benchmark computes Pi to 10 decimal places
with the same `multiply_small` and `divide_small` routines as Pi-50, enables
`DWT.CYCCNT` around the calculation, counts 32-bit counter wraps at each outer
column, stores the result in RAM, and verifies the generated digits are
`031415926535`. Using the smaller digit count keeps the uncached run short
while exercising the same instruction/data flash-line misses; the RAM result
avoids the UART driver's cache-sensitive pacing loop.

| Measurement | I-cache enabled | I-cache bypassed | Cache effect |
|---|---:|---:|---:|
| 10-digit Pi calculation | 1,183,632 cycles (59.18 ms) | 150,377,806 cycles (7.51889 s) | 127.05x speedup, 149,194,174 cycles saved |
| Counter wraps | 0 | 0 | Exact 32-bit counts |

Caching eliminates 99.21% of the calculation cycles. The gain is large
because, with `CCR.IC=0`, each instruction request is a direct single-beat
AHB read. The W25Q64 engine still has one 16-byte line buffer per port, but
the tight helper loop alternates between adjacent flash lines, so every such
transition pays another 5,408-cycle `3Bh` line fill.

The cache-off bring-up also exposed and led to fixing a W25Q64 engine address
race: a data line fill selected before an arriving instruction fetch could
have its combinational line-reader address switched during the start cycle.
The selected address is now latched in `active_addr_q`; the directed and
streaming concurrent-port checks in `tb_m3_w25q64_ahb` cover the fix.

### Single-lane versus dual-lane with I-cache bypassed

The same 10-digit RAM-result benchmark was then run with `CCR.IC=0` in both
XIP modes. Only boot RAM word `0x00000FFC` (`XIP_MODE[0]`) changed between
runs. Both runs produced the correct `031415926535` digits and zero counter
wraps.

| Measurement | 03h single | 3Bh dual | 3Bh improvement |
|---|---:|---:|---:|
| Calculation cycles | 229,295,918 | 150,377,806 | 78,918,112 saved, 1.5248x |
| Calculation time at 20 MHz | 11.46480 s | 7.51889 s | 3.94591 s saved (34.42%) |

This is close to the theoretical line-fill ratio of `8,320 / 5,408 =
1.5385`: with the instruction cache bypassed, almost all elapsed time is in
16-byte flash line fills, so the dual-output command provides almost the full
bandwidth benefit even though its gain is mostly hidden when the cache is
enabled.

## Why the 3Bh/03h gain is small

The 512-byte instruction cache (two-way, 16 sets, 32 lines) serves most code
fetches, so only cache fills pay the XIP transfer cost. At
`FLASH_CLOCK_DIV=26` and a 20 MHz system clock, one 16-byte line fill takes:

| Mode | SCLK clocks | System cycles | Time | Fill bandwidth |
|---|---:|---:|---:|---:|
| 03h single | 160 | 8,320 | 416.0 us | 38.5 kB/s |
| 3Bh dual | 104 | 5,408 | 270.4 us | 59.2 kB/s |

3Bh reduces line-fill latency by 145.6 us (35.0%) and raises fill bandwidth by
53.8% (1.538x). The measured application differences are exact multiples of
the 2,912-cycle per-line difference:

- 346,528 / 2,912 = 119 fills during Pi calculation;
- 591,136 / 2,912 = 203 fills across the complete application.

The 50-digit Pi workload is therefore compute-bound once cached; 3Bh's benefit
scales with the XIP miss rate rather than total instruction count.
