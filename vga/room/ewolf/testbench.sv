`timescale 1ns/1ps
module testbench;
    reg clk = 0, resetn = 0;
    always #5 clk = !clk;
    room #(.RAM_ADDRESS_BITS(17)) dut(
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .BTNU(1'b0), .BTND(1'b0),
        .BTNL(1'b0), .BTNR(1'b0), .BTNC(1'b0), .SW(1'b0),
        .PS2_CLK(1'b1), .PS2_DATA(1'b1), .UART_TXD_IN(1'b1)
    );
    integer writes = 0;
    always @(posedge clk) begin
        if (dut.trap && resetn) $fatal(1, "CPU trapped at pc=%h", dut.cpu.reg_pc);
        if (dut.transfer && dut.serial_write) $write("%c", dut.wdata[7:0]);
        if (dut.transfer && dut.framebuffer_selected) writes <= writes + 1;
        if (dut.transfer && dut.swap) begin
            if (writes < 16000) $fatal(1, "Expected 16000 pixels groups, got %0d", writes);
            $display("PASS: ewolf engine supplied a full frame");
            $finish;
        end
    end
    initial begin
        repeat (8) @(negedge clk);
        resetn = 1;
        #120000000;
        $fatal(1, "No frame presented");
    end
endmodule
