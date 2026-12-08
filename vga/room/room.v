module room #(
    parameter integer RAM_ADDRESS_BITS = 14
) (
    input wire CLK100MHZ, CPU_RESETN, BTNU, BTNC, BTND, BTNL, BTNR,
    input wire [0:0] SW,
    input wire PS2_CLK, PS2_DATA, UART_TXD_IN,
    output wire [0:0] LED,
    output reg [3:0] VGA_R, VGA_G, VGA_B,
    output reg VGA_HS, VGA_VS,
    output wire UART_RXD_OUT
);
    wire clk = CLK100MHZ;
    (* ASYNC_REG = "TRUE", shreg_extract = "no" *) reg [3:0] reset_pipe = 0;
    always @(posedge clk) reset_pipe <= {reset_pipe[2:0], CPU_RESETN};
    wire resetn = reset_pipe[3];
    reg [5:0] buttons_raw = 0, buttons = 0;
    always @(posedge clk) begin
        buttons_raw <= {SW[0], BTNU, BTNR, BTNL, BTND, BTNC};
        buttons <= buttons_raw;
    end

    wire [5:0] keyboard_keys;
    wire [31:0] keyboard_diagnostics;
    keyboard keyboard_input(clk, resetn, PS2_CLK, PS2_DATA, keyboard_keys, keyboard_diagnostics);

    wire remote_input;
    wire [5:0] remote_keys;
    serial_keys serial_input(clk, resetn, UART_TXD_IN, remote_input, remote_keys);
    wire [5:0] selected_keys = remote_input ? remote_keys : keyboard_keys;

    wire trap, valid;
    reg ready = 0;
    wire [31:0] addr, wdata;
    wire [3:0] wstrb;
    wire [31:0] rdata;
    picorv32 #(
        .STACKADDR(32'd1 << RAM_ADDRESS_BITS), .ENABLE_FAST_MUL(1), .ENABLE_DIV(1),
        .BARREL_SHIFTER(1), .TWO_CYCLE_ALU(1)
    ) cpu (
        .clk(clk), .resetn(resetn), .trap(trap),
        .mem_valid(valid), .mem_ready(ready), .mem_addr(addr),
        .mem_wdata(wdata), .mem_wstrb(wstrb), .mem_rdata(rdata),
        .pcpi_wr(1'b0), .pcpi_rd(32'b0), .pcpi_wait(1'b0),
        .pcpi_ready(1'b0), .irq(32'b0)
    );

    wire ram_selected = addr < (32'd1 << RAM_ADDRESS_BITS);
    wire framebuffer_selected = addr[31:16] == 16'h1000;
    wire swap = addr == 32'h20000008 && |wstrb;
    wire serial_write = addr == 32'h2000000c && |wstrb;
    reg front = 0, visible = 0;
    reg [31:0] ticks = 0, ram_data, io_data;
    (* ram_style = "block" *) reg [31:0] ram [0:(1 << (RAM_ADDRESS_BITS-2))-1];
    initial $readmemh("build/firmware.hex", ram);
    always @(posedge clk) ram_data <= ram[addr[RAM_ADDRESS_BITS-1:2]];
    assign rdata = ram_selected ? ram_data : io_data;

    reg [1:0] divider = 0;
    reg [9:0] x = 0, y = 0;
    wire pixel_tick = divider == 3;
    wire blank_start = pixel_tick && x == 0 && y == 480;
    wire draw = x < 640 && y >= 40 && y < 440;
    wire [9:0] image_y = y - 10'd40;
    wire [7:0] row = image_y[8:1];
    wire [13:0] video_word = draw ? {row, 6'b0} + {2'b0, row, 4'b0} +
                                  {7'b0, x[9:3]} : 14'd0;
    (* ram_style = "block" *) reg [31:0] frames [0:32767];
    reg [31:0] video_data;
    wire [7:0] pixel = video_data >> {x[2:1], 3'b0};

    reg [9:0] tx_shift = 10'h3ff;
    reg [3:0] tx_bits = 0;
    reg [9:0] tx_divider = 0;
    wire transfer = resetn && valid && !ready &&
        (!swap || blank_start) && (!serial_write || tx_bits == 0);
    assign UART_RXD_OUT = tx_shift[0];
    assign LED[0] = trap || (visible && ticks[24]);

    reg frame_write = 0;
    reg [14:0] frame_write_address;
    reg [31:0] write_data;
    reg [3:0] ram_write = 0;
    reg [RAM_ADDRESS_BITS-3:0] ram_write_address;

    always @(posedge clk) begin
        video_data <= frames[{front, video_word}];
        frame_write <= transfer && framebuffer_selected && (&wstrb);
        frame_write_address <= {!front, addr[15:2]};
        write_data <= wdata;
        ram_write <= (transfer && ram_selected) ? wstrb : 4'b0;
        ram_write_address <= addr[RAM_ADDRESS_BITS-1:2];
        if (frame_write)
            frames[frame_write_address] <= write_data;
        if (ram_write[0]) ram[ram_write_address][7:0] <= write_data[7:0];
        if (ram_write[1]) ram[ram_write_address][15:8] <= write_data[15:8];
        if (ram_write[2]) ram[ram_write_address][23:16] <= write_data[23:16];
        if (ram_write[3]) ram[ram_write_address][31:24] <= write_data[31:24];
        if (!resetn) begin
            ready <= 0;
            visible <= 0;
            front <= 0;
            ticks <= 0;
            tx_shift <= 10'h3ff;
            tx_bits <= 0;
            tx_divider <= 0;
        end else begin
            ticks <= ticks + 1'b1;
            ready <= transfer;
            if (transfer) begin
                io_data <= addr[4] ? keyboard_diagnostics :
                           addr[2] ? ticks : {19'b0, remote_input, selected_keys, buttons};
                if (swap) begin
                    front <= !front;
                    visible <= 1;
                end
            end
            if (transfer && serial_write) begin
                tx_shift <= {1'b1, wdata[7:0], 1'b0};
                tx_bits <= 10;
                tx_divider <= 867;
            end else if (tx_bits != 0) begin
                if (tx_divider == 0) begin
                    tx_shift <= {1'b1, tx_shift[9:1]};
                    tx_bits <= tx_bits - 1'b1;
                    tx_divider <= 867;
                end else begin
                    tx_divider <= tx_divider - 1'b1;
                end
            end
        end

        divider <= divider + 1'b1;
        if (pixel_tick) begin
            VGA_HS <= !(x >= 656 && x < 752);
            VGA_VS <= !(y >= 490 && y < 492);
            {VGA_R, VGA_G, VGA_B} <= draw && visible ?
                {pixel[7:5], pixel[7], pixel[4:2], pixel[4], pixel[1:0], pixel[1:0]} : 12'b0;
            if (x == 799) begin
                x <= 0;
                y <= y == 524 ? 10'd0 : y + 1'b1;
            end else begin
                x <= x + 1'b1;
            end
        end
    end
endmodule
