# Timing optimization and verification

The October 23, 2026 revision split the longest logic paths in the [80 MHz reference design](https://github.com/BarryLee911/tt-sky-adc3542-ddr/commit/19251b9). After reset release, its data and output-enable signals match the reference five core clocks later (62.5 ns at 80 MHz). Asserting reset still clears the output data on the next rising edge. The level settings, handoff interval, alternating TYPE slots and three-fragment amplitude format keep their original cadence.

## Changes to the datapath

| Reference path | Change |
| --- | --- |
| The slow-corner path from the reset pin through the measurement reset tree had −2.19 ns of setup slack. | Register the incoming data, configuration and reset. Register the measurement reset before distributing it to the count and amplitude logic. |
| A 22-bit divider comparison and enable logic drove the 2,048-bit history register. | Register the sample-selection strobe and its 14-bit sample together. |
| The longest register-to-register path had −1.12 ns of setup slack. It selected one of 16 history entries, added a 25-bit block sum and updated a 29-bit moving sum. | Split the operation across four stages. Compute absolute magnitude, accumulate one period, subtract the expired period from the new one, then update the moving sum. |

The amplitude accumulator produces the same integer three clocks later. Delays on the output count, configuration and reset align the external interface with the full five-clock pipeline. The optimized layout has 2,893 sequential cells. [Production RTL](../src/project.v) · [Routed timing and its limits](working-point.md)

## Pin equivalence

The testbench drives the reference and optimized designs with the same inputs. An independent integer model checks the reference counts and sums. A four-state comparison checks the optimized `uo_out`, `uio_out` and `uio_oe` against the reference pins from five edges earlier. Reset has its own clear check. The reference core differs from its original source only in its module name. [Reference core](../test/reference/project_adc3542_ddr_orig.v) · [Reference accumulator](../test/reference/meanabs_candidate.v) · [Pin checker](../test/ddr/pin_equiv.v)

The archived Icarus Verilog 12.0 run covered random input, zero, full scale, midpoint, two synthetic streams, both code formats, repeated or missing half-words, reset within a pair and a shortened handoff. It also exercised all 23 divider settings and complete measurement windows at levels 1, 2, 3 and 5.

| Archived functional result | Count |
| --- | ---: |
| Regression cases passed | 15 |
| Selected samples / reference COUNT checks | 2,301,970 / 4,295,693 |
| Reassembled amplitude frames | 622,743 |
| Pin comparisons / mismatches | 41,028,847 / 0 |
| Reset-clear checks | 238 |
| Injected framing errors / resets in the stream tests | 8 / 4 |

The [Verilog version of the cocotb pin test](../test/ddr/tb_official_equiv.v) also passed on each design. It observed 16,566 amplitude frames and 8,002 COUNT checks on the reference, and 16,564 frames and 7,999 checks on the optimized design. The five extra clocks move the last few outputs beyond the fixed capture intervals. [Regression data and logs](../validation_opt/) · [Archived source hashes](../validation_opt/sha256_sources.txt)

## Reproduction and source history

The [test instructions](../test/README.md) cover the regression, gate-level test, phase model and host decoder. To run the optimized pin test without cocotb, use these commands from the repository root with Icarus Verilog installed.

```sh
iverilog -g2012 -o off_opt.vvp test/ddr/tb_official_equiv.v src/project.v
vvp -n off_opt.vvp
```

The [build provenance](../build_provenance.json) records the earlier level-1 design (`11c630e`) and the multilevel revision (`51f1efa`). The 8-bit and 12-bit prototypes are in [test/reference](../test/reference/). The production flow uses the single source listed in [info.yaml](../info.yaml).
