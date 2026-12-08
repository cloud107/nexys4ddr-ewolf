`timescale 1ns/1ps
module serial_keys_tb;
    reg clk = 0, resetn = 0, rx = 1;
    always #5 clk = !clk;
    wire enabled;
    wire [5:0] keys;
    serial_keys #(.CLKS_PER_BIT(16), .INPUT_TIMEOUT(200)) dut(clk, resetn, rx, enabled, keys);

    task send(input [7:0] packet);
        @(negedge clk) rx = 0;
        repeat (16) @(negedge clk);
        for (integer i = 0; i < 8; i = i + 1) begin
            rx = packet[i];
            repeat (16) @(negedge clk);
        end
        rx = 1;
        repeat (16) @(negedge clk);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        resetn = 1;
        send(8'h84);
        if (!enabled || keys != 4) $fatal(1, "A press not received");
        repeat (20) begin
            send(8'h84);
            if (keys != 4) $fatal(1, "Long hold interrupted");
        end
        send(8'h80);
        if (keys != 0) $fatal(1, "A release not applied");
        send(8'h88);
        if (keys != 8) $fatal(1, "D press not received");
        repeat (201) @(negedge clk);
        if (!enabled || keys != 0) $fatal(1, "Lost input did not expire safely");
        send(8'h40);
        if (enabled || keys != 0) $fatal(1, "Disconnect command did not restore PS/2");
        $display("PASS: serial press, unlimited hold, release, and communication timeout");
        $finish;
    end
endmodule
