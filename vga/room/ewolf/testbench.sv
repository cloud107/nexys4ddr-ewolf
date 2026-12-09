`timescale 1ns/1ps
module testbench;
    parameter integer RAM_BITS = 17;
    parameter integer RAM_BYTES = 1 << RAM_BITS;
    parameter integer FRAME_TIMEOUT_NS = 120000000;
    parameter integer INDEXED_VIEW = 0;
    parameter integer WALL_HW = 0;
    parameter integer RAM_TAIL_BYTES = 0;
    parameter integer FRAME_SIGNATURE = 0;
    parameter integer SPRITE_ROM_BANKS = 0;
    reg clk = 0, resetn = 0;
    always #5 clk = !clk;
    room #(.RAM_ADDRESS_BITS(RAM_BITS), .RAM_BYTES(RAM_BYTES), .RAM_TAIL_BYTES(RAM_TAIL_BYTES),
           .INDEXED_VIEW(INDEXED_VIEW), .WALL_HW(WALL_HW), .SPRITE_ROM_BANKS(SPRITE_ROM_BANKS)) dut(
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .BTNU(1'b0), .BTND(1'b0),
        .BTNL(1'b0), .BTNR(1'b0), .BTNC(1'b0), .SW(1'b0),
        .PS2_CLK(1'b1), .PS2_DATA(1'b1), .UART_TXD_IN(1'b1)
    );
    localparam DIRECT = INDEXED_VIEW >= 6;
    localparam integer VIEW_WIDTH = INDEXED_VIEW == 13 ? 720 : DIRECT ? 448 + (INDEXED_VIEW - 6) * 32 :
        INDEXED_VIEW >= 3 ? 384 + (INDEXED_VIEW - 3) * 32 : 320;
    localparam integer VIEW_WORDS = VIEW_WIDTH * VIEW_WIDTH / 16;
    localparam integer BANK_WORDS = INDEXED_VIEW >= 5 ? VIEW_WORDS + 3200 : 16384;
    localparam integer HUD_BASE = DIRECT ? VIEW_WORDS : 12800;
    integer sx, sy;
    integer sig_i, sig_base;
    reg [31:0] scene_sig, hud_sig;
    integer writes = 0;
    integer swaps = 0;
    integer hud_writes = 0;
    reg [15:0] logical_write_address;
    always @(posedge clk) logical_write_address <= dut.cpu_frame_word;
    reg scanout_passed = 0;
    reg [HUD_BASE+3199:0] covered = 0;
    wire [11:0] rgb = {dut.VGA_R, dut.VGA_G, dut.VGA_B};
    reg checking = 0;
    integer checked = 0;
    reg [31:0] word_data;
    reg [7:0] expected;
    reg [11:0] expected_rgb;
    reg [3:0] index;
    always @(posedge clk) if (checking && dut.pixel_tick && dut.draw) begin
        if (dut.row < 160) begin
            sx = dut.x * VIEW_WIDTH / 640;
            sy = (dut.y - 40) * VIEW_WIDTH / 640;
            if (INDEXED_VIEW >= 3 && (dut.scaled_x !== sx || dut.scaled_y !== sy))
                $fatal(1, "Scaler phase mismatch at %0d,%0d", dut.x, dut.y);
            word_data = dut.frames[BANK_WORDS * dut.front + (VIEW_WIDTH / 8) * sy + sx / 8];
            index = (word_data >> (8 * ((sx / 2) % 4) + (sx % 2 ? 0 : 4))) & 15;
            expected = dut.palette[index];
        end else begin
            word_data = dut.frames[BANK_WORDS * dut.front + (INDEXED_VIEW >= 5 ? VIEW_WORDS - 12800 : 0) + 80 * dut.row + dut.x / 8];
            expected = word_data >> (8 * ((dut.x / 2) % 4));
        end
        expected_rgb = INDEXED_VIEW >= 2 && dut.row < 160 ? dut.palette[index] :
            {expected[7:5], expected[7], expected[4:2], expected[4], expected[1:0], expected[1:0]};
        #1;
        if ((^expected_rgb) === 1'bx || rgb !== expected_rgb)
            $fatal(1, "VGA output differs from expected color");
        checked = checked + 1;
        if (checked == 640 * 400) begin
            $display("PASS: complete indexed viewport and RGB332 HUD scanout");
            scanout_passed <= 1;
            checking <= 0;
            if (INDEXED_VIEW < 2) $finish;
        end
    end
    always @(posedge clk) begin
        if (dut.trap && resetn) $fatal(1, "CPU trapped at pc=%h", dut.cpu.reg_pc);
        if (dut.transfer && dut.serial_write) $write("%c", dut.wdata[7:0]);
        if (dut.transfer && dut.framebuffer_selected) writes <= writes + 1;
        if (INDEXED_VIEW && dut.frame_write) begin
            covered[logical_write_address] <= 1'b1;
            if (logical_write_address >= HUD_BASE)
                hud_writes <= hud_writes + 1;
        end
        if (dut.transfer && dut.swap) begin
            if (INDEXED_VIEW) begin
                if ((&covered[VIEW_WORDS-1:0]) !== 1'b1 ||
                    (swaps < 2 && (&covered[HUD_BASE+3199:HUD_BASE]) !== 1'b1))
                    $fatal(1, "Packed viewport or initial HUD is incomplete");
                if (FRAME_SIGNATURE && DIRECT && swaps < 2) begin
                    sig_base = dut.front ? 0 : BANK_WORDS;
                    scene_sig = 32'h811c9dc5;
                    hud_sig = 32'h811c9dc5;
                    for (sig_i = 0; sig_i < VIEW_WORDS; sig_i = sig_i + 1)
                        scene_sig = (scene_sig ^ dut.frames[sig_base+sig_i]) * 32'h01000193;
                    for (sig_i = 0; sig_i < 3200; sig_i = sig_i + 1)
                        hud_sig = (hud_sig ^ dut.frames[sig_base+HUD_BASE+sig_i]) * 32'h01000193;
                    $display("FRAME_SIGNATURE %0d %08x %08x", swaps, scene_sig, hud_sig);
                end
                if (swaps == 0) checking <= 1;
                if (INDEXED_VIEW >= 2 && swaps == 2) begin
                    if (!scanout_passed || hud_writes != 0)
                        $fatal(1, "Unchanged HUD was not reused");
                    $display("PASS: both HUD buffers initialized; unchanged HUD reused");
                    $finish;
                end
                swaps <= swaps + 1;
                covered <= 0;
                hud_writes <= 0;
            end else begin
                if (writes < 16000) $fatal(1, "Expected 16000 pixel groups, got %0d", writes);
                $display("PASS: ewolf engine supplied a full frame");
                $finish;
            end
        end
    end
    initial begin
        repeat (8) @(negedge clk);
        resetn = 1;
        #(FRAME_TIMEOUT_NS);
        $fatal(1, "No frame presented");
    end
endmodule
