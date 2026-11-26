# Simulating the ADC3543 readout

The cocotb test drives the Tiny Tapeout pins and decodes the output just as a host would. The standalone Icarus regression checks word assembly, the sampling divider and the integer results against reference implementations.

## Pin-level RTL test

Start in the repository root with Python, GNU Make and Icarus Verilog on your path. CI uses Python 3.11 for this test. The [Makefile](Makefile) already selects [the production RTL](../src/project.v).

```sh
python -m pip install -r test/requirements.txt
cd test
make -B
python -m cocotb_tools.check_results results.xml
```

The [test](test.py) checks startup, level selection, full-scale and midscale inputs, the TYPE handoff, output tags and recovery after a framing error. It includes full windows at levels 1 and 2 and selected-sample counts at level 5. Checking `results.xml` also catches assertion failures when Make exits successfully.

To inspect the trace, run either viewer from `test/`.

```sh
gtkwave tb.fst tb.gtkw
```

```sh
surfer tb.fst
```

For VCD output, change the dump filename in [tb.v](tb.v) to `tb.vcd` in your local copy and run `make -B FST=`. [cocotb documentation](https://docs.cocotb.org/en/stable/) · [Tiny Tapeout HDL testing guide](https://tinytapeout.com/hdl/testing/)

## Gate-level test

The [GDS workflow](../.github/workflows/gds.yaml) runs the same pin test against the hardened netlist. To reproduce it locally, set `PDK_ROOT` to the directory containing `sky130A`. Place the hardened top-level Verilog netlist in `test/gate_level_netlist.v`. Run the following commands from `test/`.

```sh
make -B GATES=yes
python -m cocotb_tools.check_results results.xml
```

The RTL test uses a 12.5 ns clock. The gate-level test uses a 1 µs clock for the unit-delay cell models. Static timing results for the routed layout are in the [working-point notes](../docs/working-point.md).

## DDR and arithmetic regression

From the repository root, use Python 3.12 and Icarus Verilog with both `iverilog` and `vvp` on your path.

```sh
pip install -r tools/requirements.txt
python tools/run_tests.py prepare
python tools/run_tests.py compile
python tools/run_tests.py run
python tools/timing_sweep.py compile
python tools/timing_sweep.py run
python tools/host_protocol.py
python tools/run_tests.py integrity
```

The generator rebuilds the synthetic clean and interference inputs from published parameters and verifies them against the [fixture hashes](fixtures/manifest.json). These are artificial ADC codes. The tests cover both input formats, exhaustive word reconstruction, random and boundary values, all 23 real divider intervals, window arithmetic at levels 1, 2, 3 and 5, snapshot consistency and reset recovery. The phase sweep checks that its 2,025 delay cases reproduce the documented [external timing limit](../docs/interface-and-timing.md).

Local reports go to `build/reports/`. The [DDR workflow](../.github/workflows/ddr-regression.yaml) uploads them as `ddr-regression-results`. The [optimization run](../validation_opt/) contains the earlier pin-equivalence logs, while the [historical level 1 report](../docs/local-validation-summary.json) covers only the original single-level tests.
