`timescale 1ns/1ps
module keyboard_tb;
    reg clk = 0, resetn = 0, ps2_clk = 1, ps2_data = 1;
    always #5 clk = !clk;
    wire [5:0] keys;
    keyboard #(.FRAME_TIMEOUT(256), .PREFIX_TIMEOUT(2048),
               .TURN_TICK_CYCLES(100), .TURN_HOLD_TICKS(120), .TURN_REPEAT_TICKS(16)) dut(clk, resetn, ps2_clk, ps2_data, keys, );

    task send_bit(input value);
        ps2_data = value;
        #200 ps2_clk = 0;
        #200 ps2_clk = 1;
        #200;
    endtask

    task send_code(input [7:0] code, input corrupt);
        send_bit(0);
        for (integer i = 0; i < 8; i = i + 1)
            send_bit(code[i]);
        send_bit((~^code) ^ corrupt);
        send_bit(1);
    endtask

    task expect_keys(input [5:0] expected);
        if (keys !== expected)
            $fatal(1, "Wanted key state %b, got %b", expected, keys);
    endtask

    initial begin
        #103 resetn = 1;
        send_code(8'h1d, 0);  // W
        send_code(8'he0, 0);
        send_code(8'h75, 0);  // Up
        send_code(8'he0, 0);
        send_code(8'h74, 0);  // Right
        expect_keys(5'b01001);
        send_code(8'hf0, 0);
        send_code(8'h1d, 0);
        expect_keys(5'b01001);  // Up still held
        send_code(8'he0, 0);
        send_code(8'hf0, 0);
        #6000;
        send_code(8'h75, 0);
        expect_keys(5'b01000);
        send_code(8'h24, 0);
        expect_keys(6'b101000);
        send_code(8'hf0, 0);
        send_code(8'h24, 0);
        send_code(8'h29, 0);
        expect_keys(5'b11000);
        send_code(8'h72, 1);
        expect_keys(5'b00000);
        send_code(8'h1b, 0);
        expect_keys(5'b00010);
        send_code(8'haa, 0);
        expect_keys(5'b00000);
        send_code(8'h23, 0);
        send_bit(0);
        #3000;
        expect_keys(5'b00000);
        send_code(8'h1c, 0);
        #50000;
        send_code(8'h1c, 0);
        #9000;
        expect_keys(6'b000100);
        #12000;
        expect_keys(6'b000000);
        $display("PASS: PS/2 presses, releases, combined keys, and recovery");
        $finish;
    end
endmodule
