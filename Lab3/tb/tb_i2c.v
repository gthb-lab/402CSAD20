//------------------------------------------------------------------------------
// Тестбенч    : tb_i2c
// Призначення : Функціональна верифікація I2C Master (i2c_top).
//
// Що робить тестбенч:
//   * генерує CLK 24 МГц та сигнал RESET;
//   * підтягує лінії SCL і SDA до 1 (pullup) - як резистори на платі;
//   * містить поведінкову модель I2C Slave з адресою 0x4D і одним
//     регістром s_mem: модель декодує START, адресу, R/W, дані, видає ACK
//     і при читанні передає вміст регістра;
//   * ТЕСТ 1 (Tx): запис байтів 0x9A і 0x36 - перевіряється, що Slave
//     отримав саме ці байти і підтвердив їх (ACK);
//   * ТЕСТ 2 (Rx): читання регістра Slave (0x36 після запису, потім
//     0xC5, записане моделлю напряму) - перевіряється rd_data;
//   * ТЕСТ 3: звернення до відсутньої адреси 0x12 (запис і читання) -
//     очікується NACK.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_i2c;

    localparam integer CLK_FREQ   = 24_000_000;
    localparam integer SCL_FREQ   = 200_000;
    localparam real    CLK_PER    = 1.0e9 / CLK_FREQ; // 24 МГц, 41.67 нс
    localparam [6:0]   SLAVE_ADDR = 7'h4D;
    localparam [6:0]   BAD_ADDR   = 7'h12;

    // Сигнали DUT
    reg        clk      = 1'b0;
    reg        rst      = 1'b1;
    reg  [6:0] addr     = 7'h00;
    reg        wr_start = 1'b0;
    reg  [7:0] wr_data  = 8'h00;
    reg        rd_start = 1'b0;
    wire [7:0] rd_data;
    wire       rd_valid, busy, wr_done, nack;
    wire       scl, sda;

    // Підтягувальні резистори шини
    pullup (scl);
    pullup (sda);

    // Модель Slave: відкритий стік на SDA
    reg        s_oe     = 1'b0;
    reg  [7:0] s_mem    = 8'h00;   // регістр Slave
    integer    s_wr_cnt = 0;       // кількість прийнятих записів
    reg        s_mack   = 1'b0;    // рівень SDA на 9-му такті читання (NACK = 1)
    assign sda = s_oe ? 1'b0 : 1'bz;

    // Захоплення результатів читання
    reg  [7:0] rd_last  = 8'h00;
    integer    rd_cnt   = 0;
    integer    err_cnt  = 0;

    //--------------------------------------------------------------------------
    // Тестований пристрій
    //--------------------------------------------------------------------------
    i2c_top #(.CLK_FREQ(CLK_FREQ), .SCL_FREQ(SCL_FREQ)) dut (
        .clk(clk), .rst(rst), .addr(addr),
        .wr_start(wr_start), .wr_data(wr_data),
        .rd_start(rd_start), .rd_data(rd_data), .rd_valid(rd_valid),
        .busy(busy), .wr_done(wr_done), .nack(nack),
        .scl(scl), .sda(sda)
    );

    //--------------------------------------------------------------------------
    // Генератор тактового сигналу
    //--------------------------------------------------------------------------
    always #(CLK_PER / 2) clk = ~clk;

    //--------------------------------------------------------------------------
    // Поведінкова модель I2C Slave (адреса 0x4D, один регістр)
    //--------------------------------------------------------------------------
    reg [7:0] s_byte;
    integer   s_i;
    initial begin
        forever begin
            @(negedge sda);
            if (scl === 1'b1) begin                    // умова START
                for (s_i = 7; s_i >= 0; s_i = s_i - 1) begin
                    @(posedge scl); s_byte[s_i] = sda; // адреса + R/W
                end
                @(negedge scl);
                if (s_byte[7:1] == SLAVE_ADDR) begin
                    s_oe = 1'b1;                       // ACK на адресу
                    @(negedge scl);
                    s_oe = 1'b0;
                    if (s_byte[0] == 1'b0) begin       // ЗАПИС
                        for (s_i = 7; s_i >= 0; s_i = s_i - 1) begin
                            @(posedge scl); s_byte[s_i] = sda;
                        end
                        @(negedge scl);
                        s_oe = 1'b1;                   // ACK на дані
                        @(negedge scl);
                        s_oe     = 1'b0;
                        s_mem    = s_byte;
                        s_wr_cnt = s_wr_cnt + 1;
                    end else begin                     // ЧИТАННЯ
                        for (s_i = 7; s_i >= 0; s_i = s_i - 1) begin
                            s_oe = ~s_mem[s_i];        // біт на SDA (MSB first)
                            @(negedge scl);
                        end
                        s_oe = 1'b0;                   // відпускаємо SDA
                        @(posedge scl);
                        s_mack = sda;                  // відповідь Master
                    end
                end
            end
        end
    end

    //--------------------------------------------------------------------------
    // Лічильник прочитаних байтів
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rd_valid) begin
            rd_last <= rd_data;
            rd_cnt  <= rd_cnt + 1;
        end
    end

    //--------------------------------------------------------------------------
    // Задачі запуску транзакцій
    //--------------------------------------------------------------------------
    task i2c_write(input [6:0] a, input [7:0] d);
        begin
            @(posedge clk);
            addr     <= a;
            wr_data  <= d;
            wr_start <= 1'b1;
            @(posedge clk);
            wr_start <= 1'b0;
            @(posedge wr_done);
            #2000;
        end
    endtask

    task i2c_read(input [6:0] a);
        begin
            @(posedge clk);
            addr     <= a;
            rd_start <= 1'b1;
            @(posedge clk);
            rd_start <= 1'b0;
            @(negedge busy);
            #2000;
        end
    endtask

    //--------------------------------------------------------------------------
    // Основний сценарій
    //--------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_i2c.vcd");
        $dumpvars(0, tb_i2c);
        $timeformat(-6, 1, " us", 10);

        rst = 1'b1;
        #200;
        @(posedge clk);
        rst <= 1'b0;
        #5000;

        // ТЕСТ 1: запис
        $display("=== TEST 1: Tx - master write to slave 0x4D ===");
        i2c_write(SLAVE_ADDR, 8'h9A);
        if (s_mem === 8'h9A && !nack && s_wr_cnt == 1)
            $display("TEST1 OK  : write 0x9A -> slave reg = 0x%h, ACK", s_mem);
        else begin
            $display("TEST1 FAIL: slave reg = 0x%h, nack = %b", s_mem, nack);
            err_cnt = err_cnt + 1;
        end
        i2c_write(SLAVE_ADDR, 8'h36);
        if (s_mem === 8'h36 && !nack && s_wr_cnt == 2)
            $display("TEST1 OK  : write 0x36 -> slave reg = 0x%h, ACK", s_mem);
        else begin
            $display("TEST1 FAIL: slave reg = 0x%h, nack = %b", s_mem, nack);
            err_cnt = err_cnt + 1;
        end

        // ТЕСТ 2: читання
        $display("=== TEST 2: Rx - master read from slave 0x4D ===");
        i2c_read(SLAVE_ADDR);
        if (rd_cnt == 1 && rd_last === 8'h36 && s_mack === 1'b1)
            $display("TEST2 OK  : read slave reg -> rd_data = 0x%h, master NACK", rd_last);
        else begin
            $display("TEST2 FAIL: rd_data = 0x%h", rd_last);
            err_cnt = err_cnt + 1;
        end
        s_mem = 8'hC5;                                  // Slave змінює регістр сам
        i2c_read(SLAVE_ADDR);
        if (rd_cnt == 2 && rd_last === 8'hC5)
            $display("TEST2 OK  : read slave reg -> rd_data = 0x%h, master NACK", rd_last);
        else begin
            $display("TEST2 FAIL: rd_data = 0x%h", rd_last);
            err_cnt = err_cnt + 1;
        end

        // ТЕСТ 3: відсутня адреса
        $display("=== TEST 3: access to absent address 0x12 ===");
        i2c_write(BAD_ADDR, 8'h7B);
        if (nack && s_wr_cnt == 2)
            $display("TEST3 OK  : write to 0x12 -> NACK, slave reg unchanged (0x%h)", s_mem);
        else begin
            $display("TEST3 FAIL: nack = %b", nack);
            err_cnt = err_cnt + 1;
        end
        i2c_read(BAD_ADDR);
        if (nack && rd_cnt == 2)
            $display("TEST3 OK  : read from 0x12 -> NACK, rd_valid not asserted");
        else begin
            $display("TEST3 FAIL: nack = %b, rd_cnt = %0d", nack, rd_cnt);
            err_cnt = err_cnt + 1;
        end
        #15000;

        if (err_cnt == 0)
            $display("=== ALL TESTS PASSED ===");
        else
            $display("=== ERRORS: %0d ===", err_cnt);
        $display("simulation finished @%t", $realtime);
        $finish;
    end

endmodule
