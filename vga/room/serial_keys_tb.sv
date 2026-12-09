`timescale 1ns/1ps
module serial_keys_tb;
    reg clk = 0, resetn = 0, rx = 1;
    always #5 clk = !clk;
    wire enabled;
    wire [5:0] keys;
    reg mouse_read = 0;
    wire [1:0] strafe_keys;
    wire signed [9:0] mouse_delta;
    serial_keys #(.CLKS_PER_BIT(16), .INPUT_TIMEOUT(640)) dut(clk, resetn, rx, enabled, keys,
                                                          mouse_read, mouse_delta, strafe_keys);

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
        send(8'hc1);
        if (strafe_keys != 1 || keys != 8) $fatal(1, "Left strafe corrupted turn keys");
        send(8'hc2);
        if (strafe_keys != 2) $fatal(1, "Right strafe failed");
        send(8'hc0);
        if (strafe_keys != 0) $fatal(1, "Strafe release failed");
        send(8'h88);
        send(8'h1f); // +31
        send(8'h20); // -32
        if (mouse_delta !== -10'sd1 || keys != 8) $fatal(1, "Signed sum or keyboard state incorrect");
        @(negedge clk) mouse_read = 1;
        @(negedge clk) mouse_read = 0;
        if (mouse_delta !== 0) $fatal(1, "Mouse read did not consume motion");
        repeat (18) begin
            send(8'h80);
            send(8'h1f);
        end
        if (mouse_delta !== 10'sd511) $fatal(1, "Positive saturation failed");
        send(8'h00);
        if (mouse_delta !== 0) $fatal(1, "Mouse clear failed");
        repeat (17) begin
            send(8'h80);
            send(8'h20);
        end
        if (mouse_delta !== -10'sd512) $fatal(1, "Negative saturation failed");
        repeat (641) @(negedge clk);
        if (mouse_delta !== 0) $fatal(1, "Stale mouse motion did not expire");
        send(8'h80);
        if (mouse_delta !== 0) $fatal(1, "Expired motion resurfaced");
        send(8'h03);
        send(8'h40);
        if (mouse_delta !== 0 || enabled) $fatal(1, "Disconnect did not clear motion");
        send(8'h88);
        send(8'hc1);
        repeat (641) @(negedge clk);
        if (strafe_keys != 0) $fatal(1, "Stale strafe did not expire");
        if (!enabled || keys != 0) $fatal(1, "Lost input did not expire safely");
        send(8'h40);
        if (enabled || keys != 0) $fatal(1, "Disconnect command did not restore PS/2");
        $display("PASS: serial press, unlimited hold, release, and communication timeout");
        $finish;
    end
endmodule
