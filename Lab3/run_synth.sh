#!/bin/sh
# Синтез для Lattice iCE40 HX8K: Yosys -> nextpnr
set -e
cd "$(dirname "$0")/synth"
S=../src
yosys -p "read_verilog $S/i2c_clk_gen.v $S/i2c_master_tx.v $S/i2c_master_rx.v $S/i2c_top.v; synth_ice40 -top i2c_top -json i2c_top.json; stat" | tee yosys.log
nextpnr-ice40 --hx8k --package ct256 --json i2c_top.json --freq 24 --pcf-allow-unconstrained --asc i2c_top.asc 2>&1 | tee nextpnr.log
