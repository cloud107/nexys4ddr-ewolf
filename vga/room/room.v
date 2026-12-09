module room #(
    parameter integer RAM_ADDRESS_BITS = 14,
    parameter integer RAM_BYTES = 1 << RAM_ADDRESS_BITS,
    parameter integer INDEXED_VIEW = 0,
    parameter integer WALL_HW = 0,
    parameter integer RAM_TAIL_BYTES = 0,
    parameter integer SPRITE_ROM_BANKS = 0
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
    wire mouse_read;
    wire [1:0] strafe_keys;
    wire signed [9:0] mouse_delta;
    serial_keys serial_input(clk, resetn, UART_TXD_IN, remote_input, remote_keys,
                             mouse_read, mouse_delta, strafe_keys);
    wire [5:0] selected_keys = remote_input ? remote_keys : keyboard_keys;

    wire trap, valid;
    reg ready = 0;
    wire [31:0] addr, wdata;
    wire [3:0] wstrb;
    wire [31:0] rdata;
    picorv32 #(
        .STACKADDR(RAM_BYTES), .ENABLE_FAST_MUL(1), .ENABLE_DIV(1),
        .BARREL_SHIFTER(1), .TWO_CYCLE_ALU(1)
    ) cpu (
        .clk(clk), .resetn(resetn), .trap(trap),
        .mem_valid(valid), .mem_ready(ready), .mem_addr(addr),
        .mem_wdata(wdata), .mem_wstrb(wstrb), .mem_rdata(rdata),
        .pcpi_wr(1'b0), .pcpi_rd(32'b0), .pcpi_wait(1'b0),
        .pcpi_ready(1'b0), .irq(32'b0)
    );

    wire ram_selected = addr < RAM_BYTES;
    localparam DIRECT_VIEW = INDEXED_VIEW >= 6;
    localparam integer FB_ADDR_BITS = INDEXED_VIEW == 13 ? 16 : DIRECT_VIEW ? 15 : 14;
    wire framebuffer_selected = (addr >> (FB_ADDR_BITS+2)) == (32'h10000000 >> (FB_ADDR_BITS+2));
    wire sprite_selected = SPRITE_ROM_BANKS != 0 && addr[31:17] == (32'h11000000 >> 17);
    wire [31:0] sprite_data;
    wire sprite_ready;
    wire [FB_ADDR_BITS-1:0] cpu_frame_word = addr[FB_ADDR_BITS+1:2];
    reg [31:0] frame_cpu_data;
    wire swap = addr == 32'h20000008 && |wstrb;
    wire serial_write = addr == 32'h2000000c && |wstrb;
    reg front = 0, visible = 0;
    reg [31:0] ticks = 0, ram_data, io_data;
    localparam integer RAM_MAIN_BYTES = RAM_BYTES - RAM_TAIL_BYTES;
    wire ram_tail_selected = RAM_TAIL_BYTES != 0 && addr >= RAM_MAIN_BYTES;
    wire [31:0] ram_tail_data;
    (* ram_style = "block" *) reg [31:0] ram [0:RAM_MAIN_BYTES/4-1];
    initial $readmemh("build/firmware.hex", ram);
    always @(posedge clk) ram_data <= ram[addr[RAM_ADDRESS_BITS-1:2]];
    generate if (SPRITE_ROM_BANKS != 0) begin : sprite_rom
        wire [31:0] bank_data [0:31];
        reg [4:0] bank;
        reg [31:0] data;
        reg [1:0] pending = 0;
        genvar b;
        for (b = 0; b < 32; b = b + 1) begin : banks
            if (b < SPRITE_ROM_BANKS) begin : populated
                localparam [7:0] TENS = 8'h30 + b / 10;
                localparam [7:0] ONES = 8'h30 + b % 10;
                (* ram_style = "logic" *) reg [31:0] rom [0:1023];
                reg [31:0] read_data;
                initial $readmemh({"build/sprite-", TENS, ONES, ".hex"}, rom);
                always @(posedge clk) read_data <= rom[addr[11:2]];
                assign bank_data[b] = read_data;
            end else assign bank_data[b] = 0;
        end
        always @(posedge clk) begin
            if (!resetn || !valid || !sprite_selected || ready || (|wstrb)) pending <= 0;
            else if (pending == 0) begin
                bank <= addr[16:12];
                pending <= 1;
            end else if (pending == 1) begin
                data <= bank_data[bank];
                pending <= 2;
            end
        end
        assign sprite_data = data;
        assign sprite_ready = pending == 2;
    end else begin : no_sprite_rom
        assign sprite_data = 0;
        assign sprite_ready = 0;
    end endgenerate
    // High-resolution builds register both the read source and the final word.
    // The source ports latch their data on the request edge, before this mux.
    localparam PIPE_READ = SPRITE_ROM_BANKS != 0;
    reg read_pending = 0;
    reg [4:0] read_source;
    reg [31:0] read_response;
    assign rdata = PIPE_READ ? read_response :
        ram_selected ? (ram_tail_selected ? ram_tail_data : ram_data) :
        (DIRECT_VIEW && framebuffer_selected) ? frame_cpu_data : sprite_selected ? sprite_data : io_data;

    reg [1:0] divider = 0;
    reg [9:0] x = 0, y = 0;
    wire pixel_tick = divider == 3;
    wire blank_start = pixel_tick && x == 0 && y == 480;
    wire draw = x < 640 && y >= 40 && y < 440;
    wire [9:0] image_y = y - 10'd40;
    wire [7:0] row = image_y[8:1];
    wire indexed = INDEXED_VIEW && row < 160;
    localparam WIDE_VIEW = INDEXED_VIEW >= 3;
    localparam integer WIDE_WIDTH = INDEXED_VIEW == 13 ? 720 : DIRECT_VIEW ? 448 + (INDEXED_VIEW - 6) * 32 : 384 + (INDEXED_VIEW - 3) * 32;
    localparam integer SCALE_UNIT = INDEXED_VIEW == 13 ? 8 : 20;
    localparam integer SCALE_STEP = INDEXED_VIEW == 13 ? 9 : WIDE_WIDTH / 32;
    localparam integer SCALE_WHOLE = SCALE_STEP / SCALE_UNIT;
    localparam [4:0] SCALE_REMAINDER = SCALE_STEP % SCALE_UNIT;
    localparam [4:0] SCALE_WRAP = SCALE_UNIT - SCALE_REMAINDER;
    localparam RGB444_VIEW = INDEXED_VIEW >= 2;
    reg [(DIRECT_VIEW ? 9 : 8):0] scaled_x = 0;
    reg [(DIRECT_VIEW ? 8 : 7):0] scaled_y = 0;
    reg [4:0] phase_x = 0, phase_y = 0;
    // Wide view -> 640x320: source coordinate = floor(output coordinate * WIDE_WIDTH / 640).
    localparam integer VIEW_WORDS = WIDE_WIDTH * WIDE_WIDTH / 16;
    localparam COMPACT_VIEW = INDEXED_VIEW == 5;
    localparam integer FRAME_WORDS = COMPACT_VIEW || DIRECT_VIEW ? VIEW_WORDS + 3200 : 16384;
    localparam integer PHYS_ADDR_BITS = $clog2(2 * FRAME_WORDS);
    wire [FB_ADDR_BITS-1:0] indexed_word = WIDE_VIEW ?
        (scaled_y * (WIDE_WIDTH / 8)) + (scaled_x >> 3) :
        80 * row + (x >> 4);
    wire [FB_ADDR_BITS-1:0] rgb_word = 80 * row + (x >> 3) +
        (DIRECT_VIEW ? VIEW_WORDS - 12800 : 0);
    wire [FB_ADDR_BITS-1:0] video_word = !draw ? 0 : indexed ? indexed_word : rgb_word;
    function [PHYS_ADDR_BITS-1:0] frame_address;
        input bank;
        input [FB_ADDR_BITS-1:0] word_index;
        reg [PHYS_ADDR_BITS-1:0] offset;
        begin
            offset = COMPACT_VIEW && word_index >= 12800 ?
                word_index - 12800 + VIEW_WORDS : word_index;
            frame_address = (bank ? FRAME_WORDS : 0) + offset;
        end
    endfunction
    (* ram_style = "block" *) reg [31:0] frames [0:2*FRAME_WORDS-1];
    reg [31:0] video_data;
    reg [(RGB444_VIEW ? 12 : 8)-1:0] palette [0:15];
    reg campaign_overlay = 0;
    wire [7:0] rgb_pixel = video_data >> {x[2:1], 3'b0};
    // Left pixel is stored in the high nibble of each byte.
    wire [2:0] packed_pixel = WIDE_VIEW ? scaled_x[2:0] : x[3:1];
    wire [3:0] palette_index = video_data >> {packed_pixel[2:1], !packed_pixel[0], 2'b0};
    wire overlay = campaign_overlay && row >= 23 && row < 27 && x >= 192 && x < 448;
    wire [7:0] pixel = indexed ? (overlay ? 8'h5d : palette[palette_index][7:0]) : rgb_pixel;
    wire [11:0] expanded_pixel = {pixel[7:5], pixel[7], pixel[4:2], pixel[4], pixel[1:0], pixel[1:0]};
    wire [11:0] output_pixel = RGB444_VIEW && indexed && !overlay ? palette[palette_index] : expanded_pixel;

    reg [9:0] tx_shift = 10'h3ff;
    reg [3:0] tx_bits = 0;
    reg [9:0] tx_divider = 0;
    // Wall MMIO: 16 texture words at +0x00, frac/step at +0x40/+0x44,
    // command at +0x48 (pixel slot, count, starting viewport word).
    // Reading any wall register acts as a completion fence.
    wire wall_selected = WALL_HW && DIRECT_VIEW && addr[31:7] == (32'h20000100 >> 7);
    wire wall_busy, wall_read, wall_write;
    wire [FB_ADDR_BITS-1:0] wall_word;
    wire wall_bank;
    wire [31:0] wall_data;
    wire [3:0] wall_mask;
    wire transfer = resetn && valid && !ready && !read_pending &&
        (!swap || blank_start) && (!serial_write || tx_bits == 0) &&
        !(wall_busy && (wall_selected || framebuffer_selected || swap)) &&
        (!sprite_selected || sprite_ready || (|wstrb));
    wire delay_read = PIPE_READ && transfer && !(|wstrb);
    always @(posedge clk) begin
        read_pending <= resetn && delay_read;
        if (delay_read) begin
            read_source <= {ram_selected && !ram_tail_selected,
                            ram_selected && ram_tail_selected,
                            DIRECT_VIEW && framebuffer_selected, sprite_selected,
                            !ram_selected && !(DIRECT_VIEW && framebuffer_selected) && !sprite_selected};
        end
        if (read_pending)
            read_response <= ({32{read_source[4]}} & ram_data) |
                             ({32{read_source[3]}} & ram_tail_data) |
                             ({32{read_source[2]}} & frame_cpu_data) |
                             ({32{read_source[1]}} & sprite_data) |
                             ({32{read_source[0]}} & io_data);
    end
    assign mouse_read = transfer && addr == 32'h20000014 && !(|wstrb);
    assign UART_RXD_OUT = tx_shift[0];
    assign LED[0] = trap || (visible && ticks[24]);

    reg frame_write = 0;
    reg [PHYS_ADDR_BITS-1:0] frame_write_address;
    reg [3:0] frame_mask;
    wire frame_valid = DIRECT_VIEW ? cpu_frame_word < FRAME_WORDS :
        (!COMPACT_VIEW || cpu_frame_word < VIEW_WORDS ||
         (cpu_frame_word >= 12800 && cpu_frame_word < 16000));
    wire [PHYS_ADDR_BITS-1:0] frame_cpu_address = wall_busy ? frame_address(wall_bank, wall_word) :
        frame_write ? frame_write_address : frame_address(!front, cpu_frame_word);
    wire [3:0] back_mask = wall_busy ? wall_mask : frame_mask;
    wire [31:0] back_data = wall_busy ? wall_data : write_data;
    reg [31:0] write_data;
    reg [3:0] ram_write = 0;
    reg [RAM_ADDRESS_BITS-3:0] ram_write_address;
    generate if (RAM_TAIL_BYTES != 0) begin : split_ram
        // Both the main region and tail are aligned to the tail size.
        localparam integer TAIL_BITS = $clog2(RAM_TAIL_BYTES/4);
        (* ram_style = "distributed" *) reg [31:0] tail [0:RAM_TAIL_BYTES/4-1];
        reg [31:0] read_word;
        reg [3:0] write_mask;
        reg [TAIL_BITS-1:0] write_address;
        assign ram_tail_data = read_word;
        always @(posedge clk) begin
            read_word <= tail[addr[TAIL_BITS+1:2]];
            write_mask <= (transfer && ram_selected && ram_tail_selected) ? wstrb : 4'b0;
            write_address <= addr[TAIL_BITS+1:2];
            if (write_mask[0]) tail[write_address][7:0] <= write_data[7:0];
            if (write_mask[1]) tail[write_address][15:8] <= write_data[15:8];
            if (write_mask[2]) tail[write_address][23:16] <= write_data[23:16];
            if (write_mask[3]) tail[write_address][31:24] <= write_data[31:24];
        end
    end else begin : no_split_ram
        assign ram_tail_data = 0;
    end endgenerate


    always @(posedge clk) if (WIDE_VIEW && pixel_tick) begin
        if (x == 799) begin
            scaled_x <= 0;
            phase_x <= 0;
            if (y == 39) begin
                scaled_y <= 0;
                phase_y <= 0;
            end else if (y >= 40 && y < 359) begin
                if (phase_y >= SCALE_WRAP) begin
                    scaled_y <= scaled_y + SCALE_WHOLE + 1;
                    phase_y <= phase_y - SCALE_WRAP;
                end else begin
                    scaled_y <= scaled_y + SCALE_WHOLE;
                    phase_y <= phase_y + SCALE_REMAINDER;
                end
            end
        end else if (x < 639) begin
            if (phase_x >= SCALE_WRAP) begin
                scaled_x <= scaled_x + SCALE_WHOLE + 1;
                phase_x <= phase_x - SCALE_WRAP;
            end else begin
                scaled_x <= scaled_x + SCALE_WHOLE;
                phase_x <= phase_x + SCALE_REMAINDER;
            end
        end
    end

    always @(posedge clk)
        video_data <= frames[frame_address(front, video_word)];

    generate if (WALL_HW && DIRECT_VIEW) begin : wall_renderer
        reg [31:0] texture [0:15];
        reg [31:0] frac, step;
        reg [FB_ADDR_BITS-1:0] word_index;
        reg [8:0] left = 0;
        reg [2:0] slot;
        reg bank, writing;
        wire [31:0] tex_word = texture[frac[21:18]];
        wire [3:0] texel = tex_word >> {frac[17:16], 3'b000};
        wire [4:0] shift = {slot[2:1], !slot[0], 2'b00};
        wire in_range = word_index < VIEW_WORDS && frac[31:22] == 0;
        assign wall_busy = left != 0;
        assign wall_read = wall_busy && !writing && in_range;
        assign wall_write = wall_busy && writing && in_range;
        assign wall_bank = bank;
        assign wall_word = word_index;
        assign wall_data = (frame_cpu_data & ~(32'hf << shift)) | ({28'b0, texel} << shift);
        assign wall_mask = 4'b0001 << slot[2:1];
        always @(posedge clk) begin
            if (!resetn) begin
                left <= 0;
                writing <= 0;
            end else if (wall_busy) begin
                if (!in_range) left <= 0;
                else if (writing) begin
                    left <= left - 1'b1;
                    word_index <= word_index + WIDE_WIDTH / 8;
                    frac <= frac + step;
                    writing <= 0;
                end else writing <= 1;
            end else if (transfer && wall_selected && (&wstrb)) begin
                if (addr[6:2] < 16) texture[addr[5:2]] <= wdata;
                else case (addr[6:2])
                    16: frac <= wdata;
                    17: step <= wdata;
                    18: begin
                        word_index <= wdata[FB_ADDR_BITS-1:0];
                        left <= wdata[24:16];
                        slot <= wdata[29:27];
                        bank <= !front;
                        writing <= 0;
                    end
                    default: ;
                endcase
            end
        end
    end else begin : no_wall_renderer
        assign wall_busy = 0;
        assign wall_read = 0;
        assign wall_write = 0;
        assign wall_word = 0;
        assign wall_bank = 0;
        assign wall_data = 0;
        assign wall_mask = 0;
    end endgenerate

    generate if (DIRECT_VIEW) begin : direct_frame_port
        always @(posedge clk) begin
            if (frame_write || wall_write) begin
                if (back_mask[0]) frames[frame_cpu_address][7:0] <= back_data[7:0];
                if (back_mask[1]) frames[frame_cpu_address][15:8] <= back_data[15:8];
                if (back_mask[2]) frames[frame_cpu_address][23:16] <= back_data[23:16];
                if (back_mask[3]) frames[frame_cpu_address][31:24] <= back_data[31:24];
            end else if (wall_read || (transfer && framebuffer_selected && !(|wstrb))) begin
                frame_cpu_data <= (wall_read || frame_valid) ? frames[frame_cpu_address] : 32'b0;
            end
        end
    end else begin : legacy_frame_port
        always @(posedge clk)
            if (frame_write) frames[frame_write_address] <= write_data;
    end endgenerate

    always @(posedge clk) begin
        if (INDEXED_VIEW && transfer && addr[31:6] == (32'h20000040 >> 6) && (&wstrb))
            palette[addr[5:2]] <= wdata[(RGB444_VIEW ? 12 : 8)-1:0];
        frame_write <= transfer && framebuffer_selected && frame_valid &&
            (DIRECT_VIEW ? (|wstrb) : (&wstrb));
        frame_mask <= wstrb;
        frame_write_address <= frame_address(!front, cpu_frame_word);
        write_data <= wdata;
        ram_write <= (transfer && ram_selected && !ram_tail_selected) ? wstrb : 4'b0;
        ram_write_address <= addr[RAM_ADDRESS_BITS-1:2];
        if (ram_write[0]) ram[ram_write_address][7:0] <= write_data[7:0];
        if (ram_write[1]) ram[ram_write_address][15:8] <= write_data[15:8];
        if (ram_write[2]) ram[ram_write_address][23:16] <= write_data[23:16];
        if (ram_write[3]) ram[ram_write_address][31:24] <= write_data[31:24];
        if (!resetn) begin
            ready <= 0;
            visible <= 0;
            campaign_overlay <= 0;
            front <= 0;
            ticks <= 0;
            tx_shift <= 10'h3ff;
            tx_bits <= 0;
            tx_divider <= 0;
        end else begin
            ticks <= ticks + 1'b1;
            ready <= (transfer && !delay_read) || read_pending;
            if (transfer) begin
                io_data <= wall_selected ? 32'b0 : mouse_read ? {{22{mouse_delta[9]}}, mouse_delta} :
                           addr == 32'h20000018 ? {30'b0, strafe_keys} :
                           addr[4] ? keyboard_diagnostics :
                           addr[2] ? ticks : {19'b0, remote_input, selected_keys, buttons};
                if (swap) begin
                    front <= !front;
                    visible <= 1;
                    if (INDEXED_VIEW) campaign_overlay <= wdata[1];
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
                output_pixel : 12'b0;
            if (x == 799) begin
                x <= 0;
                y <= y == 524 ? 10'd0 : y + 1'b1;
            end else begin
                x <= x + 1'b1;
            end
        end
    end
endmodule
