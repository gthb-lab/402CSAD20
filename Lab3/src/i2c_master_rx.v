//------------------------------------------------------------------------------
// Модуль      : i2c_master_rx
// Призначення : Приймач I2C Master - транзакція ЧИТАННЯ одного байта:
//               START, адреса(7 біт)+R, ACK від Slave, 8 біт від Slave,
//               NACK від Master (останній байт), STOP.
//
// Логіка роботи:
//   1. START, ADDR, AACK - як у передавача, але біт R/W = 1.
//   2. DATA : Master відпускає SDA, генерує SCL і у фазі q2 (SCL = 1)
//             вдвигає біт SDA у зсувний регістр справа (MSB приходить першим).
//   3. MNACK: Master не тягне SDA (NACK) - сигнал Slave, що читання закінчено.
//   4. STOP : rx_data <= shreg, імпульс rx_valid (якщо адресу підтверджено).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module i2c_master_rx (
    input  wire       clk,       // системний такт
    input  wire       rst,       // синхронне скидання
    input  wire       qtick,     // строб фаз від i2c_clk_gen
    input  wire       start,     // запит на читання (1 такт)
    input  wire [6:0] addr,      // 7-бітна адреса Slave
    input  wire       sda_in,    // поточний рівень лінії SDA
    output reg        scl_oe,    // 1 - тягнути SCL в 0
    output reg        sda_oe,    // 1 - тягнути SDA в 0
    output wire       busy,      // 1 поки йде транзакція
    output reg  [7:0] rx_data,   // прочитаний байт
    output reg        rx_valid,  // імпульс 1 такт: байт прочитано
    output reg        nack       // 1 - Slave не підтвердив адресу
);

    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_ADDR  = 3'd2,
                     S_AACK  = 3'd3,
                     S_DATA  = 3'd4,
                     S_MNACK = 3'd5,
                     S_STOP  = 3'd6;

    reg [2:0] state   = S_IDLE;
    reg [1:0] q       = 2'd0;
    reg [2:0] bit_idx = 3'd7;
    reg [7:0] shreg   = 8'h00;
    reg       nack_r  = 1'b0;

    assign busy = (state != S_IDLE);

    initial begin
        scl_oe   = 1'b0;
        sda_oe   = 1'b0;
        rx_data  = 8'h00;
        rx_valid = 1'b0;
        nack     = 1'b0;
    end

    always @(posedge clk) begin
        rx_valid <= 1'b0;

        if (rst) begin
            state   <= S_IDLE;
            q       <= 2'd0;
            scl_oe  <= 1'b0;
            sda_oe  <= 1'b0;
            rx_data <= 8'h00;
            nack    <= 1'b0;
        end else if (state == S_IDLE) begin
            scl_oe <= 1'b0;
            sda_oe <= 1'b0;
            if (start) begin
                shreg  <= {addr, 1'b1};      // адреса + біт R = 1
                nack_r <= 1'b0;
                q      <= 2'd0;
                state  <= S_START;
            end
        end else if (qtick) begin
            q <= q + 1'b1;
            case (state)

                // START: SDA 1 -> 0 при SCL = 1
                S_START: begin
                    case (q)
                        2'd1: sda_oe <= 1'b1;
                        2'd3: begin
                            scl_oe  <= 1'b1;
                            bit_idx <= 3'd7;
                            state   <= S_ADDR;
                        end
                        default: ;
                    endcase
                end

                // Передача адреси + R (MSB first)
                S_ADDR: begin
                    case (q)
                        2'd0: sda_oe <= ~shreg[7];
                        2'd1: scl_oe <= 1'b0;
                        2'd3: begin
                            scl_oe <= 1'b1;
                            shreg  <= {shreg[6:0], 1'b0};
                            if (bit_idx == 3'd0)
                                state <= S_AACK;
                            else
                                bit_idx <= bit_idx - 1'b1;
                        end
                        default: ;
                    endcase
                end

                // ACK від Slave на адресу
                S_AACK: begin
                    case (q)
                        2'd0: sda_oe <= 1'b0;
                        2'd1: scl_oe <= 1'b0;
                        2'd2: if (sda_in) nack_r <= 1'b1;
                        2'd3: begin
                            scl_oe <= 1'b1;
                            if (!nack_r && !sda_in) begin
                                bit_idx <= 3'd7;
                                state   <= S_DATA;
                            end else
                                state <= S_STOP;
                        end
                    endcase
                end

                // Прийом 8 біт від Slave: вибірка SDA у фазі q2 (SCL = 1)
                S_DATA: begin
                    case (q)
                        2'd0: sda_oe <= 1'b0;
                        2'd1: scl_oe <= 1'b0;
                        2'd2: shreg  <= {shreg[6:0], sda_in};
                        2'd3: begin
                            scl_oe <= 1'b1;
                            if (bit_idx == 3'd0)
                                state <= S_MNACK;
                            else
                                bit_idx <= bit_idx - 1'b1;
                        end
                    endcase
                end

                // NACK від Master: SDA відпущена (= 1) на 9-му такті
                S_MNACK: begin
                    case (q)
                        2'd0: sda_oe <= 1'b0;
                        2'd1: scl_oe <= 1'b0;
                        2'd3: begin
                            scl_oe <= 1'b1;
                            state  <= S_STOP;
                        end
                        default: ;
                    endcase
                end

                // STOP: SDA 0 -> 1 при SCL = 1, видача результату
                S_STOP: begin
                    case (q)
                        2'd0: sda_oe <= 1'b1;
                        2'd1: scl_oe <= 1'b0;
                        2'd2: sda_oe <= 1'b0;
                        2'd3: begin
                            nack  <= nack_r;
                            if (!nack_r) begin
                                rx_data  <= shreg;
                                rx_valid <= 1'b1;
                            end
                            state <= S_IDLE;
                        end
                    endcase
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
