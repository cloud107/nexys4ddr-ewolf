`timescale 1ns/1ps
module framebuffer_bus_tb;
    localparam [31:0] BASE = 32'h10000000;
    parameter integer INDEXED_VIEW = 8;
    parameter integer SPRITE_ROM_BANKS = 0;
    localparam integer WIDTH = INDEXED_VIEW == 13 ? 720 : 448 + (INDEXED_VIEW - 6) * 32;
    localparam integer SCENE_WORDS = WIDTH * WIDTH / 16, BANK_WORDS = SCENE_WORDS + 3200;
    reg [31:0] sprite_first [0:1023], sprite_next [0:1023];
    reg clk = 0, resetn = 0;
    always #5 clk = !clk;
    localparam integer MAIN_BYTES = 8192, TOTAL_BYTES = MAIN_BYTES + 8192;
    room #(.RAM_ADDRESS_BITS(14), .RAM_BYTES(TOTAL_BYTES),
           .RAM_TAIL_BYTES(8192), .INDEXED_VIEW(INDEXED_VIEW),
           .SPRITE_ROM_BANKS(SPRITE_ROM_BANKS)) dut(
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .BTNU(1'b0), .BTND(1'b0),
        .BTNL(1'b0), .BTNR(1'b0), .BTNC(1'b0), .SW(1'b0),
        .PS2_CLK(1'b1), .PS2_DATA(1'b1), .UART_TXD_IN(1'b1)
    );
    reg bus_valid = 0;
    reg [31:0] bus_addr, bus_data;
    reg [3:0] bus_mask;
    integer accepted = 0;
    always @(posedge clk) if (dut.transfer) accepted <= accepted + 1;

    task access(input [31:0] addr, input [3:0] mask,
                input [31:0] data, input [31:0] expected);
        integer before_count, wait_cycles;
        begin
            @(negedge clk);
            before_count = accepted;
            wait_cycles = 0;
            if (SPRITE_ROM_BANKS != 0 && !mask) begin
                wait_cycles = 1;
                if (addr[31:17] == (32'h11000000 >> 17)) wait_cycles = 3;
            end
            bus_addr = addr;
            bus_mask = mask;
            bus_data = data;
            bus_valid = 1;
            @(posedge clk); #1;
            repeat (wait_cycles) begin
                if (dut.ready !== 1'b0) $fatal(1, "Early ACK at %h", addr);
                @(posedge clk); #1;
            end
            if (dut.ready !== 1'b1) $fatal(1, "Missing ACK at %h", addr);
            if (!mask && dut.rdata !== expected)
                $fatal(1, "Read %h, got %h expected %h", addr, dut.rdata, expected);
            // Drop valid at the next edge as PicoRV32 does after observing ready.
            @(posedge clk); #1;
            bus_valid = 0;
            if (accepted != before_count + 1)
                $fatal(1, "Expected exactly one transfer at %h", addr);
        end
    endtask

    initial begin
        force dut.valid = bus_valid;
        force dut.addr = bus_addr;
        force dut.wstrb = bus_mask;
        force dut.wdata = bus_data;
        repeat (8) @(negedge clk);
        resetn = 1;
        repeat (24) @(negedge clk);
        access(MAIN_BYTES-4, 4'hf, 32'h11223344, 0);
        access(MAIN_BYTES, 4'hf, 32'h55667788, 0);
        access(MAIN_BYTES+1, 4'h2, 32'h0000aa00, 0);
        access(MAIN_BYTES, 4'h0, 0, 32'h5566aa88);
        access(MAIN_BYTES-4, 4'h0, 0, 32'h11223344);
        access(TOTAL_BYTES-4, 4'hf, 32'hfeedbeef, 0);
        access(TOTAL_BYTES-4, 4'h0, 0, 32'hfeedbeef);
        access(MAIN_BYTES, 4'h0, 0, 32'h5566aa88);
        $display("PASS: split RAM boundary, byte writes, readback, and endpoint");
        if (SPRITE_ROM_BANKS >= 2) begin
            $readmemh("build/sprite-00.hex", sprite_first);
            $readmemh("build/sprite-01.hex", sprite_next);
            access(32'h11000ffc, 0, 0, sprite_first[1023]);
            access(32'h11001000, 0, 0, sprite_next[0]);
            access(32'h11001004, 0, 0, sprite_next[1]);
            access(32'h11000ffc, 4'hf, 32'hdeadbeef, 0);
            access(32'h11000ffc, 0, 0, sprite_first[1023]);
            $display("PASS: sprite ROM bank boundary and read-only behavior");
        end
        if (INDEXED_VIEW == 13) begin
            access(BASE + 32'h20000, 4'hf, 32'h13579abc, 0);
            access(BASE + 32'h20000, 0, 0, 32'h13579abc);
        end
        dut.frames[0] = 32'h98765432;
        access(BASE, 4'hf, 32'h11223344, 0);
        access(BASE + 1, 4'h2, 32'h0000aa00, 0);
        access(BASE, 4'h0, 0, 32'h1122aa44);
        access(BASE + SCENE_WORDS*4, 4'hf, 32'h87654321, 0);
        access(BASE + SCENE_WORDS*4, 4'h0, 0, 32'h87654321);
        access(BASE + (BANK_WORDS-1)*4, 4'hf, 32'h89abcdef, 0);
        access(BASE + BANK_WORDS*4, 4'hf, 32'hdeadbeef, 0);
        access(BASE + BANK_WORDS*4, 4'h0, 0, 0);
        access(BASE + (BANK_WORDS-1)*4, 4'h0, 0, 32'h89abcdef);
        if (dut.frames[0] !== 32'h98765432) $fatal(1, "CPU modified front bank");

        @(negedge clk);
        bus_addr = 32'h20000008; bus_mask = 4'hf; bus_data = 1; bus_valid = 1;
        repeat (8) @(negedge clk);
        if (dut.front || dut.ready) $fatal(1, "Swap outside blanking");
        force dut.blank_start = 1'b1;
        @(posedge clk); #1;
        if (!dut.front || !dut.ready) $fatal(1, "No swap at blanking");
        release dut.blank_start;
        @(posedge clk); #1; bus_valid = 0;
        access(BASE, 4'h0, 0, 32'h98765432);
        access(BASE, 4'hc, 32'hbeef0000, 0);
        access(BASE, 4'h0, 0, 32'hbeef5432);
        if (dut.frames[BANK_WORDS] !== 32'h1122aa44) $fatal(1, "Swap did not isolate banks");
        $display("PASS: byte masks, packed HUD, bounds, readback, vblank and bank isolation");
        $finish;
    end
endmodule
