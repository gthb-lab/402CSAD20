//------------------------------------------------------------------------------
// Модуль      : i2c_clk_gen
// Призначення : Дільник тактової частоти для I2C Master.
//               Формує однотактовий строб qtick з частотою 4 * SCL_FREQ.
//               Кожен біт I2C ділиться на 4 фази (q0..q3):
//                 q0 - SCL = 0, Master виставляє SDA;
//                 q1 - фронт SCL (0 -> 1);
//                 q2 - SCL = 1, вибірка SDA;
//                 q3 - спад SCL (1 -> 0).
//
// Приклад     : CLK_FREQ = 24 МГц, SCL_FREQ = 200 кГц
//               DIVISOR = round(24e6 / (4 * 200e3)) = 30
//               фактична частота SCL = 24e6 / (30 * 4) = 200 кГц (0 %)
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module i2c_clk_gen #(
    parameter integer CLK_FREQ = 24_000_000,  // частота системного такту, Гц
    parameter integer SCL_FREQ = 200_000      // бажана частота SCL, Гц
) (
    input  wire clk,     // системний тактовий сигнал
    input  wire rst,     // синхронне скидання, активний 1
    output reg  qtick    // строб тривалістю 1 такт, 4*SCL_FREQ Гц
);

    // Коефіцієнт ділення з округленням до найближчого цілого
    localparam integer DIVISOR = (CLK_FREQ + 2 * SCL_FREQ) / (4 * SCL_FREQ);
    localparam integer CNT_W   = (DIVISOR > 1) ? $clog2(DIVISOR) : 1;

    // Лічильник тактів дільника: 0 .. DIVISOR-1
    reg [CNT_W-1:0] cnt = 0;

    initial qtick = 1'b0;

    always @(posedge clk) begin
        if (rst) begin
            cnt   <= 0;
            qtick <= 1'b0;
        end else if (cnt == DIVISOR - 1) begin
            cnt   <= 0;
            qtick <= 1'b1;
        end else begin
            cnt   <= cnt + 1'b1;
            qtick <= 1'b0;
        end
    end

endmodule
