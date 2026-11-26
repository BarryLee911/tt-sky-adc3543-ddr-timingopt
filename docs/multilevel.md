# Sampling levels

The ADC sends 40 million complete words per second at every level. The receiver checks the framing of each word. A divider selects one word in every `D = 2^(LEVEL-1)` for both the sign count and amplitude sum. Counting from zero after reset or frame reacquisition, the selected word indices are `D-1, 2D-1, 3D-1, ...`. At level 1 the core uses every word.

## Choosing a level

| LEVEL | ADC words per selected sample | Effective sample rate | Reference frequency | Time to acquire 16 periods |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 1 | 40 MS/s | 19.53125 kHz | 0.8192 ms |
| 2 | 2 | 20 MS/s | 9.765625 kHz | 1.6384 ms |
| 3 | 4 | 10 MS/s | 4.8828125 kHz | 3.2768 ms |
| 5 | 16 | 2.5 MS/s | 1.220703125 kHz | 13.1072 ms |
| 8 | 128 | 312.5 kS/s | 152.587890625 Hz | 104.8576 ms |
| 23 | 4,194,304 | 9.5367431640625 S/s | 0.004656612873 Hz | 3435.9738368 s |

For any level from 1 through 23, the selected rate is `fs = 80000000 / 2^LEVEL` samples/s. The reference frequency is `fs / 2048` Hz and the amplitude window lasts `32768 / fs` seconds. Each new period replaces the oldest of the 16. The window duration excludes initial alignment, pipeline latency and the wait for a complete output frame.

Drive the chosen level on `uio[4:0]` through reset release until the ASIC latches it, then release the shared TYPE pin. Changing the level requires another reset. Codes 0 and 24 through 31 leave configuration pending. Level 0 would require one complete word per core clock. The interface delivers one per two clocks.

## Excitation and readout

Set the external excitation to the chosen reference frequency and calibrate phase for the analog path, ADC conversion delay and first selected sample. The divider drops intervening words without applying a digital anti-alias filter. At higher levels, signals and noise above half the selected rate can fold into the measurement. Choose the analog bandwidth accordingly.

The amplitude scale stays the same because each window contains 32,768 samples. At level 23 it takes about 57.27 minutes to acquire them, although the output pin changes direction after about 1 ms. Wait for a complete tagged amplitude frame before using COUNT. A framing error restarts alignment, the divider and both measurement windows, including on a word due to be skipped. The latched level and pin direction survive the error. [Output tags and startup](info.md)

The ADC still sends a half-word every 12.5 ns at every level. Slowing DCLK alone produces repeated markers. All levels therefore share the same [board timing requirements](interface-and-timing.md).

## Test coverage

The configuration regression tries all 23 legal settings and all nine invalid codes. It drives all 32 codes again after configuration to check that the first valid setting stays latched. The divider runs through two terminal events at every legal level. At level 23 this takes 8,388,608 complete input words, with the counter starting from reset.

Full-window tests at levels 1, 2, 3 and 5 compare the count, period sums, 16-period sums and snapshots against integer reference calculations. They also exercise reset during a half-word and framing errors in skipped words. The remaining levels share that arithmetic path. At these levels the simulations stop after checking the divider intervals. The separate pin-level test exercises full windows at levels 1 and 2 and selected-sample counting at level 5. [Running the tests](../test/README.md)
