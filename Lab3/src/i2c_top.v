//------------------------------------------------------------------------------
// Модуль      : i2c_top
// Призначення : Верхній рівень I2C Master: дільник частоти, передавач
//               (запис) i2c_master_tx і приймач (читання) i2c_master_rx.
//               Обидва модулі працюють на одну шину; одночасно активний
//               лише один. Виходи *_oe об'єднуються за АБО (відкритий стік).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module i2c_top #(
    parameter integer CLK_FREQ = 24_000_000,
    parameter integer SCL_FREQ = 200_000
) (
    input  wire       clk,
    input  wire       rst,
    // керування
    input  wire [6:0] addr,       // адреса Slave
    input  wire       wr_start,   // запуск запису
    input  wire [7:0] wr_data,    // байт для запису
    input  wire       rd_start,   // запуск читання
    output wire [7:0] rd_data,    // прочитаний байт
    output wire       rd_valid,   // байт прочитано
    output wire       busy,       // шина зайнята
    output wire       wr_done,    // запис завершено
    output wire       nack,       // Slave не відповів (NACK)
    // шина I2C (відкритий стік, потрібні зовнішні підтягувальні резистори)
    inout  wire       scl,
    inout  wire       sda
);

    wire qtick;
    wire tx_scl_oe, tx_sda_oe, tx_busy, tx_nack;
    wire rx_scl_oe, rx_sda_oe, rx_busy, rx_nack;

    // Дільник частоти: 24 МГц -> 4 * 200 кГц
    i2c_clk_gen #(.CLK_FREQ(CLK_FREQ), .SCL_FREQ(SCL_FREQ)) u_clk (
        .clk(clk), .rst(rst), .qtick(qtick)
    );

    // Передавач (запис байта)
    i2c_master_tx u_tx (
        .clk(clk), .rst(rst), .qtick(qtick),
        .start(wr_start & ~rx_busy), .addr(addr), .data(wr_data),
        .sda_in(sda), .scl_oe(tx_scl_oe), .sda_oe(tx_sda_oe),
        .busy(tx_busy), .done(wr_done), .nack(tx_nack)
    );

    // Приймач (читання байта)
    i2c_master_rx u_rx (
        .clk(clk), .rst(rst), .qtick(qtick),
        .start(rd_start & ~tx_busy), .addr(addr),
        .sda_in(sda), .scl_oe(rx_scl_oe), .sda_oe(rx_sda_oe),
        .busy(rx_busy), .rx_data(rd_data), .rx_valid(rd_valid), .nack(rx_nack)
    );

    // Відкритий стік: тягнемо лінію в 0 або відпускаємо (Z)
    assign scl  = (tx_scl_oe | rx_scl_oe) ? 1'b0 : 1'bz;
    assign sda  = (tx_sda_oe | rx_sda_oe) ? 1'b0 : 1'bz;

    assign busy = tx_busy | rx_busy;
    assign nack = tx_nack | rx_nack;

endmodule
