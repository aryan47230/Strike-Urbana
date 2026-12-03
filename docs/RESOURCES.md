# Resources

| Build | LUTs | BRAM tiles | DSP48 | Setup WNS | Hardware status |
|---|---:|---:|---:|---:|---|
| Rev5 | 16,242/32,600 | 56/75 | 4/120 | +2.302 ns | User reports failed swing/release behavior |
| Rev6 | 16,350/32,600 | 56/75 | 4/120 | +1.858 ns | Build and simulations pass; board verification pending |

The 85% BRAM target is 63.75 tiles. Preserve audio ROMs and reclaim background
bitmap space when adding a projected lane texture. Measure each build.

The supplied dry-run estimate needs correction. 1500*65*20 = 1.95 million clocks,
or 39 ms at 50 MHz. Size the CPU search from measured engine throughput.
