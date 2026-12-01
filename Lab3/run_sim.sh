#!/bin/sh
# Симуляція I2C Master в Icarus Verilog + рендер осцилограм
set -e
cd "$(dirname "$0")/sim"
iverilog -g2012 -o tb_i2c.vvp ../src/i2c_clk_gen.v ../src/i2c_master_tx.v ../src/i2c_master_rx.v ../src/i2c_top.v ../tb/tb_i2c.v
vvp -n tb_i2c.vvp
mkdir -p ../img
python3 plot_waves.py tb_i2c.vcd ../img
