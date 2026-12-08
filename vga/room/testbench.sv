`timescale 1ns/1ps
module testbench;
    reg clk = 0, resetn = 0, right = 0;
    always #5 clk = !clk;
    wire [3:0] red, green, blue;
    room dut (.CLK100MHZ(clk), .CPU_RESETN(resetn), .BTNU(1'b1), .BTNC(1'b0), .SW(1'b0), .PS2_CLK(1'b1), .PS2_DATA(1'b1), .UART_TXD_IN(1'b1),
              .BTND(1'b0), .BTNL(1'b0), .BTNR(right),
              .VGA_R(red), .VGA_G(green), .VGA_B(blue));

    reg [31:0] initial_frame [0:15999];
    reg changed = 0;
    integer writes = 0, presented = 0;
    always @(posedge clk) begin
        if (dut.trap && resetn) $fatal(1, "CPU trapped");
        if (dut.transfer && dut.framebuffer_selected)
            writes <= writes + 1;
        if (dut.transfer && dut.swap) begin
            if (writes < 16000) $fatal(1, "Incomplete frame, got %0d writes", writes);
            writes <= 0;
            presented <= presented + 1;
        end
    end

    initial begin
        repeat (8) @(negedge clk);
        resetn = 1;
        wait (presented == 1);
        @(negedge clk);
        for (integer i = 0; i < 16000; i = i + 1) begin
            initial_frame[i] = dut.frames[{dut.front, 14'b0} + i];
            if (^initial_frame[i] === 1'bx)
                $fatal(1, "Unknown pixel word in initial frame");
        end
        wait (presented == 2);
        @(negedge clk);
        for (integer i = 0; i < 16000; i = i + 1)
            if (initial_frame[i] !== dut.frames[{dut.front, 14'b0} + i])
                $fatal(1, "Held up button moved the player");
        right = 1;
        wait (presented == 4);
        @(negedge clk);
        for (integer i = 0; i < 16000; i = i + 1)
            if (initial_frame[i] != dut.frames[{dut.front, 14'b0} + i])
                changed = 1;
        if (!changed) $fatal(1, "Right button did not change view");
        $display("PASS: CPU rendered four complete frames and responded to right button.");
        $finish;
    end
    initial begin
        #250000000;
        $fatal(1, "Timed out waiting for rendered frames");
    end
endmodule
