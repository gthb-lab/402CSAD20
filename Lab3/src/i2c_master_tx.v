//------------------------------------------------------------------------------
// Модуль      : i2c_master_tx
// Призначення : Передавач I2C Master - транзакція ЗАПИСУ одного байта:
//               START, адреса(7 біт)+W, ACK, байт даних, ACK, STOP.
//               Дані передаються старшим бітом вперед (MSB first).
//               Лінії SCL/SDA - відкритий стік: *_oe = 1 тягне лінію в 0,
//               *_oe = 0 відпускає лінію (1 забезпечує підтяжка).
//
// Автомат станів (FSM), кожен стан триває 4 фази qtick (q0..q3):
//   IDLE -start-> START -> ADDR(8 біт) -> AACK --ack--> DATA(8 біт) -> DACK -> STOP -> IDLE
//                                          |                                   ^
//                                          +--------------nack------------------+
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module i2c_master_tx (
    input  wire       clk,      // системний такт
    input  wire       rst,      // синхронне скидання
    input  wire       qtick,    // строб фаз від i2c_clk_gen
    input  wire       start,    // запит на запис (1 такт)
    input  wire [6:0] addr,     // 7-бітна адреса Slave
    input  wire [7:0] data,     // байт для запису
    input  wire       sda_in,   // поточний рівень лінії SDA
    output reg        scl_oe,   // 1 - тягнути SCL в 0
    output reg        sda_oe,   // 1 - тягнути SDA в 0
    output wire       busy,     // 1 поки йде транзакція
    output reg        done,     // імпульс 1 такт: транзакцію завершено
    output reg        nack      // 1 - Slave не підтвердив (за останньою транзакцією)
);

    // Кодування станів автомата
    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_ADDR  = 3'd2,
                     S_AACK  = 3'd3,
                     S_DATA  = 3'd4,
                     S_DACK  = 3'd5,
                     S_STOP  = 3'd6;

    reg [2:0] state   = S_IDLE;
    reg [1:0] q       = 2'd0;    // номер фази біта (0..3)
    reg [2:0] bit_idx = 3'd7;    // номер біта, що передається (7..0)
    reg [7:0] shreg   = 8'h00;   // зсувний регістр (MSB first)
    reg [7:0] data_r  = 8'h00;   // збережений байт даних
    reg       nack_r  = 1'b0;    // прапорець відсутності ACK у поточній транзакції

    assign busy = (state != S_IDLE);

    initial begin
        scl_oe = 1'b0;
        sda_oe = 1'b0;
        done   = 1'b0;
        nack   = 1'b0;
    end

    always @(posedge clk) begin
        done <= 1'b0;

        if (rst) begin
            state  <= S_IDLE;
            q      <= 2'd0;
            scl_oe <= 1'b0;
            sda_oe <= 1'b0;
            nack   <= 1'b0;
        end else if (state == S_IDLE) begin
            // Шина вільна: обидві лінії відпущені
            scl_oe <= 1'b0;
            sda_oe <= 1'b0;
            if (start) begin
                shreg  <= {addr, 1'b0};     // адреса + біт W = 0
                data_r <= data;
                nack_r <= 1'b0;
                q      <= 2'd0;
                state  <= S_START;
            end
        end else if (qtick) begin
            q <= q + 1'b1;
            case (state)

                // START: SDA 1 -> 0 при SCL = 1, потім SCL -> 0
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

                // Передача біта адреси або даних (MSB first)
                S_ADDR, S_DATA: begin
                    case (q)
                        2'd0: sda_oe <= ~shreg[7];   // SDA змінюється при SCL = 0
                        2'd1: scl_oe <= 1'b0;        // фронт SCL
                        2'd3: begin
                            scl_oe <= 1'b1;          // спад SCL
                            shreg  <= {shreg[6:0], 1'b0};
                            if (bit_idx == 3'd0)
                                state <= (state == S_ADDR) ? S_AACK : S_DACK;
                            else
                                bit_idx <= bit_idx - 1'b1;
                        end
                        default: ;
                    endcase
                end

                // Біт підтвердження: Master відпускає SDA і читає ACK від Slave
                S_AACK, S_DACK: begin
                    case (q)
                        2'd0: sda_oe <= 1'b0;
                        2'd1: scl_oe <= 1'b0;
                        2'd2: if (sda_in) nack_r <= 1'b1;   // 1 на SDA = NACK
                        2'd3: begin
                            scl_oe <= 1'b1;
                            if (state == S_AACK && !nack_r && !sda_in) begin
                                shreg   <= data_r;
                                bit_idx <= 3'd7;
                                state   <= S_DATA;
                            end else
                                state <= S_STOP;
                        end
                    endcase
                end

                // STOP: SDA 0 -> 1 при SCL = 1
                S_STOP: begin
                    case (q)
                        2'd0: sda_oe <= 1'b1;
                        2'd1: scl_oe <= 1'b0;
                        2'd2: sda_oe <= 1'b0;
                        2'd3: begin
                            done  <= 1'b1;
                            nack  <= nack_r;
                            state <= S_IDLE;
                        end
                    endcase
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
