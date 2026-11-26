# Clock rates and timing results

The ADC3543 sends a 14-bit word every 25 ns over seven DDR lanes. The ASIC samples one half-word per core clock and uses DCLK to identify it. Both clocks need a common timebase and an adjustable relative phase. TI rates the converter up to 65 MS/s. This design uses 40 MS/s. [TI ADC3543](https://www.ti.com/product/ADC3543)

| Quantity | Design value |
| --- | ---: |
| Core clock / period | 80 MHz / 12.5 ns |
| ADC sample rate / DCLK | 40 MS/s / 40 MHz |
| Half-word interval / lane bit rate | 12.5 ns / 80 Mbit/s |
| Level 1 reference / period | 19.53125 kHz / 51.2 µs |
| Level 1 amplitude window | 16 periods / 0.8192 ms |
| TYPE handoff interval | 80,000 core clocks / 1 ms |
| Three-fragment amplitude frame | 6 core clocks / 75 ns |

A host reading every bus word must capture data at 80 MHz. TYPE changes state on each clock, producing a 40 MHz square wave after handoff. The host can see many copies of the same amplitude estimate between updates. Tag 3 marks an invalid window. [Pin protocol](info.md)

The internal reference has 2,048 selected samples per period. At level 1, synchronize the excitation to 19.53125 kHz. An exact 10 kHz reference at the same 40 MS/s would need 4,000 samples per period and different counter and window logic. Other levels change the selected sample rate. They leave the physical DDR rate fixed. [Sampling levels](multilevel.md)

## Routed ASIC timing

The GDS build for [revision `2a19290`](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/runs/45093158314) used a 12.5 ns core clock and the Tiny Tapeout SKY130 constraints. The figures below come from `tt_submission/stats/metrics.csv` in its build artifact.

| Post-route check | Slack |
| --- | ---: |
| Setup, nominal interconnect at the typical corner (25 °C, 1.8 V) | +5.733 ns |
| Worst setup, maximum interconnect at the slow corner (100 °C, 1.6 V) | −0.893 ns |
| Worst hold across reported corners | +0.107 ns |

The slow corner misses setup at 80 MHz. The RTL pin test runs at 80 MHz and the gate-level functional test at 1 MHz to allow the unit-delay cells to settle. Neither test measures the operating frequency of fabricated silicon. Tiny Tapeout lists maximum pad frequencies of 66 MHz for inputs and 33 MHz for outputs. The target core clock and TYPE square wave both exceed those published ratings. [Tiny Tapeout GPIO specifications](https://tinytapeout.com/specs/gpio/)

## External capture timing

Across 2,025 modeled cases, the direct path has zero common sampling margin. With the illustrative level translator, the latest permitted capture edge falls 2 ns before the earliest permitted edge. Selecting a board clock phase requires measured or specified minimum and maximum delays for the ADC, translator, PCB and ASIC input path. The public build uses the platform I/O constraints. A design that instead clocks registers from forwarded DCLK would need a separate clock-tree and pad analysis. [Delay assumptions and calculations](interface-and-timing.md)

The earlier ADC3542 profile used a 40.96 MHz core and a 20.48 MS/s converter. Its example constraints and archived level 1 simulations are historical. The current RTL keeps the older module names for build compatibility. The regression uses synthetic ADC codes to check arithmetic, framing and recovery. ADC noise, effective resolution and end-to-end impedance accuracy require measurements. [Historical level 1 results](local-validation-summary.json) · [Current test instructions](../test/README.md)
