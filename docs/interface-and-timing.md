# ADC wiring and capture timing

The ASIC samples all seven data lanes and DCLK together on the rising edge of `clk`. DCLK identifies the half-word. Drive the ADC sampling clock and the ASIC clock from a common source with a known phase relationship. Each rising edge of the 80 MHz core clock must land inside a stable half-word on all eight pins.

## ADC pins and startup

| ADC signal (package pin) | ASIC input | DCLK high | Following DCLK low |
| --- | --- | --- | --- |
| D17 (18) | `ui[0]` | bit 0 | bit 7 |
| D16 (19) | `ui[1]` | bit 1 | bit 8 |
| D15 (20) | `ui[2]` | bit 2 | bit 9 |
| D14 (21) | `ui[3]` | bit 3 | bit 10 |
| D13 (22) | `ui[4]` | bit 4 | bit 11 |
| D12 (23) | `ui[5]` | bit 5 | bit 12 |
| D11 (24) | `ui[6]` | bit 6 | bit 13 |
| DCLK (26) | `ui[7]` | 1 | 0 |

Use the default 14-bit mapping in the left table of TI Figure 8-44. Figure 7-2 shows the half-word order. The family datasheet covers the ADC3543 despite the ADC3542 filename. [TI SBAS840C, pin table p. 4, parallel DDR pp. 26 and 49](https://www.ti.com/lit/ds/symlink/adc3542.pdf)

1. Follow the power, reference, clock and hardware-reset sequence on p. 73. Allow about 200,000 ADC clocks for calibration (5 ms at 40 MHz), in addition to the specified analog settling times.
2. Use SPI at up to 20 MHz. Write `0xA9` to register `0x07` for 14-bit DDR. Write `0x01` to `0x13`, wait about 1 ms for the e-fuse load, then write `0x00` to `0x13`. The load resets other SPI settings, so program those afterward. See Table 8-11 and the register description on p. 57.
3. Use the raw two's-complement output with digital downconversion disabled. The production receiver defaults to `INPUT_TWOS_COMPLEMENT=1`. An offset-binary build needs the matching ADC format and an RTL parameter of zero. Check the bit order with constant and ramp test patterns before applying an analog signal.

## Timing budget

TI gives a sample-clock falling edge to DCLK rising edge delay of 3 ns minimum, 5 ns typical and 7 ns maximum. At 25 MS/s, the data-to-DCLK specification lists a minimum of −0.4 ns and a typical value of −0.2 ns. The maximum is unspecified. Establish bounds for both edges with the actual output load, translator, PCB skew and duty cycle. Independent synchronizers on individual bits cannot preserve the word boundary. [TI timing specifications, p. 13](https://www.ti.com/lit/ds/symlink/adc3542.pdf)

Let `H = 12.5 ns` be one half-word interval and `PHI` the core capture phase after ideal launch. With earliest and latest arrivals `Amin` and `Amax`, a common phase has to satisfy both inequalities.

```
Amax + setup + uncertainty < PHI
PHI < H + Amin - hold - uncertainty
```

The [phase sweep](../tools/timing_sweep.py) checks 2,025 cases. It uses a propagation delay of 3, 5 or 7 ns, data-to-DCLK skew of ±1 ns, a falling-edge shift of ±2 ns, 1 ns setup, 0.5 ns hold and 0.5 ns uncertainty. These model assumptions come from the earlier interface study and stay in absolute nanoseconds.

| Modeled path | Strict phase interval | Common width |
| --- | --- | ---: |
| Direct | `11.5 ns < PHI < 11.5 ns` | 0 ns |
| Translator with 3 to 5 ns delay | `16.5 ns < PHI < 14.5 ns` | −2 ns |

Neither interval contains a usable phase. The direct case can decode correctly at 11.5 ns in simulation while sitting exactly on the guard boundary. A successful sweep reproduces this outcome and writes `NO_POSITIVE_COMMON_MARGIN_UNDER_PREVIOUS_ASSUMPTIONS` to `timing_validation.json`.

## Constraints and sample alignment

The [SDC fragment](../constraints/constraints_adc3542_ddr.sdc) models virtual ADC launches and checks setup and hold on all eight inputs. It accepts `H/2 < PHI < H`. A different phase convention needs corresponding virtual launch edges. The [80 MHz clock profile](../constraints/clock_profile_80mhz.tcl) supplies only the half-word interval. The [40.96 MHz example budget](../constraints/illustrative_model_budget.tcl) belongs to the older profile.

The official GDS workflow uses platform I/O constraints and does not load those board-specific fragments automatically. A physical budget needs ADC duty-cycle bounds, board and translator minimum and maximum delays across operating corners, pad slew and load, clock uncertainty and the clock tree after routing. Keep the bus timed as a single-cycle input path.

For selected word index `n` starting at zero, the reference bit is `floor((n mod 2048) / 1024)`. The core processes each complete word selected by the divider. The optimized output pins follow the reference implementation by five core clocks after reset release. Conversion delay, capture phase and initial alignment all contribute to the measured phase offset. [Sample selection](multilevel.md) · [Pipeline changes](timing-optimization.md)
