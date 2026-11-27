# Amplitude and phase readout for the TI ADC3543

This Tiny Tapeout SKY130 ASIC reads 14-bit samples of periodic signals directly from a TI ADC3543. In a bioimpedance setup, the chip measures the amplitude and folded phase of the digitized voltage response to an external AC excitation.

Seven data pins carry each sample in two halves. The chip estimates amplitude from the mean absolute deviation about midscale. To measure folded phase, it counts samples whose sign matches an internal square wave.

[![GDS](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/gds.yaml/badge.svg)](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/gds.yaml)
[![RTL test](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/test.yaml/badge.svg)](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/test.yaml)
[![DDR regression](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/ddr-regression.yaml/badge.svg)](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/ddr-regression.yaml)
[![Datasheet](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/docs.yaml/badge.svg)](https://github.com/BarryLee911/tt-sky-adc3543-ddr-timingopt/actions/workflows/docs.yaml)

## Operating point

| Quantity | At `LEVEL=1` |
| --- | --- |
| External core clock / ADC sample rate | 80 MHz target / 40 MS/s |
| Internal reference | 19.53125 kHz (2,048 samples per period) |
| Phase output | 11-bit sign-agreement count over the latest 2,048 selected samples |
| Amplitude output | 27-bit value over 16 periods (0.8192 ms), refreshed every 51.2 µs |
| Digital output bus | 11 data bits and a type bit. A complete amplitude frame takes six core clocks (75 ns). |
| Layout | 6 × 2 tiles, SKY130 |

Use a common timebase for the excitation, ADC and core. Increasing `LEVEL` lowers the reference frequency while the ADC keeps sending 40 million complete samples per second.

**80 MHz is a build target.** The routed design meets setup at the typical corner and misses it at the slow corner. The external DDR delay model also gives no common sampling phase with positive margin at 80 MHz. The repository contains simulation and layout results. Board and silicon performance remain unmeasured. [Timing results and GPIO limits](docs/working-point.md)

## Using the design

| To | Start here |
| --- | --- |
| Wire the ADC, reset the ASIC and read the first result | [Pinout and output protocol](docs/info.md) |
| Configure the ADC over SPI and choose a capture phase | [ADC interface and board timing](docs/interface-and-timing.md) |
| Choose a reference frequency or find the window length | [Sampling levels](docs/multilevel.md) |
| Read the hardware or decode captured output words | [Complete synthesizable Verilog](src/project.v) · [Python decoder](tools/host_protocol.py) |
| Run simulations and inspect waveforms | [Test instructions](test/README.md) |
| Understand the five-clock pipeline delay and its verification | [Timing optimization](docs/timing-optimization.md) |

The Tiny Tapeout top module is `tt_um_barrylee911_adc3542_ddr`. Its name comes from the earlier ADC3542 design. The converter used by this revision is the ADC3543. The project uses the [Tiny Tapeout SKY130 Verilog template](https://github.com/TinyTapeout/ttsky-verilog-template) and includes the [working-point configuration](config/working_point.json) and [source history](build_provenance.json).
