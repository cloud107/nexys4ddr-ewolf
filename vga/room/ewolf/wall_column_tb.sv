`timescale 1ns/1ps
module wall_column_tb;
    localparam [31:0] WALL = 32'h20000100, FB = 32'h10000000;
    localparam integer STRIDE = 64, SCENE = 16384, BANK = SCENE + 3200;
    reg clk = 0, resetn = 0;
    always #5 clk = !clk;
    room #(.RAM_ADDRESS_BITS(12), .INDEXED_VIEW(8), .WALL_HW(1)) dut(
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .BTNU(1'b0), .BTNC(1'b0),
        .BTND(1'b0), .BTNL(1'b0), .BTNR(1'b0), .SW(1'b0),
        .PS2_CLK(1'b1), .PS2_DATA(1'b1), .UART_TXD_IN(1'b1)
    );
    reg valid = 0;
    reg [31:0] addr, data;
    reg [3:0] mask;
    integer i, j, stalls;
    reg [31:0] pattern, expected;
    reg [31:0] actual;

    task access(input [31:0] a, input [3:0] m, input [31:0] d);
        begin
            @(negedge clk);
            addr = a; mask = m; data = d; valid = 1;
            stalls = 0;
            @(posedge clk); #1;
            while (dut.ready !== 1'b1) begin
                stalls = stalls + 1;
                if (stalls > 530) $fatal(1, "Missing ACK at %h", a);
                @(posedge clk); #1;
            end
            actual = dut.rdata;
            @(posedge clk); #1; valid = 0;
        end
    endtask

    function [3:0] sample(input integer texel);
        sample = (texel ^ (texel >> 3)) & 15;
    endfunction

    initial begin
        force dut.valid = valid;
        force dut.addr = addr;
        force dut.wstrb = mask;
        force dut.wdata = data;
        repeat (8) @(negedge clk);
        resetn = 1;
        for (i = 0; i < 256; i = i + 1) begin
            dut.frames[i*STRIDE] = 32'h13579bdf;
            dut.frames[BANK+i*STRIDE] = 32'h23456789;
        end
        dut.frames[BANK+SCENE] = 32'h76543210;
        for (i = 0; i < 16; i = i + 1) begin
            for (j = 0; j < 4; j = j + 1) pattern[j*8 +: 8] = {4'b0, sample(i*4+j)};
            access(WALL+i*4, 4'hf, pattern);
        end
        access(WALL+64, 4'hf, 0);
        access(WALL+68, 4'hf, 32'h4000);
        access(WALL+72, 4'hf, 256 << 16);
        access(FB, 0, 0);
        if (stalls < 500 || actual !== 32'h23456709) $fatal(1, "CPU read did not wait for a complete wall");
        access(WALL+64, 4'hf, 32'h1f8000);
        access(WALL+68, 4'hf, 32'h0c0000);
        access(WALL+72, 4'hf, (1 << 27) | (3 << 16) | (2*STRIDE));
        access(WALL+72, 0, 0);
        if (!stalls) $fatal(1, "Wall fence did not wait");
        for (i = 0; i < 256; i = i + 1) begin
            expected = 32'h23456789;
            expected[7:4] = sample(i / 4);
            if (i >= 2 && i < 5) expected[3:0] = sample((32'h1f8000+(i-2)*32'h0c0000) >> 16);
            if (dut.frames[BANK+i*STRIDE] !== expected || dut.frames[i*STRIDE] !== 32'h13579bdf)
                $fatal(1, "Incorrect wall pixels or bank at row %0d", i);
        end
        // Deliberately extend beyond the scene; the HUD must not be touched.
        access(WALL+64, 4'hf, 0);
        access(WALL+68, 4'hf, 0);
        access(WALL+72, 4'hf, (8 << 16) | (255*STRIDE));
        force dut.blank_start = 1'b1;
        access(32'h20000008, 4'hf, 1);
        release dut.blank_start;
        if (stalls == 0 || !dut.front || dut.frames[BANK+SCENE] !== 32'h76543210)
            $fatal(1, "Swap did not wait or wall changed HUD");
        $display("PASS: wall texture sampling, odd/even nibbles, clipping, CPU fence, HUD and swap isolation");
        $finish;
    end
endmodule
