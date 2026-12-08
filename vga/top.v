module top (
    input wire CLK100MHZ,
    output wire [0:0] LED,
    output reg [3:0] VGA_R, VGA_G, VGA_B,
    output reg VGA_HS, VGA_VS
);
    initial {VGA_HS, VGA_VS, VGA_R, VGA_G, VGA_B} = 14'h3000;
    reg [24:0] heartbeat = 0;
    assign LED[0] = heartbeat[24];

    reg [1:0] divider = 0;
    reg [9:0] x = 0, y = 0;
    wire active = x < 640 && y >= 40 && y < 440;
    wire [9:0] image_y = y - 10'd40;
    wire [8:0] row = image_y[9:1];
    wire [15:0] read_address = active ? {1'b0, row, 6'b0} +
        {row[7:0], 8'b0} + {7'b0, x[9:1]} : 16'd0;

    reg [15:0] write_address = 0;
    reg [8:0] image_x = 0;
    reg [7:0] fill_y = 0;
    reg ready = 0;
    wire border = image_x == 0 || image_x == 319 || fill_y == 0 || fill_y == 199;
    wire [7:0] color = border ? 8'hff :
        {image_x[7:5], fill_y[7:5], image_x[5:4] ^ fill_y[5:4]};
    wire [7:0] pixel;

    framebuffer fb(CLK100MHZ, !ready, write_address, color, read_address, pixel);

    always @(posedge CLK100MHZ) begin
        heartbeat <= heartbeat + 1'b1;
        divider <= divider + 1'b1;
        if (!ready) begin
            write_address <= write_address + 1'b1;
            if (image_x == 319) begin
                image_x <= 0;
                fill_y <= fill_y + 1'b1;
                if (fill_y == 199)
                    ready <= 1;
            end else begin
                image_x <= image_x + 1'b1;
            end
        end

        if (divider == 3) begin
            VGA_HS <= !(x >= 656 && x < 752);
            VGA_VS <= !(y >= 490 && y < 492);
            {VGA_R, VGA_G, VGA_B} <= active && ready ?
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

module framebuffer (
    input wire clk,
    input wire write_enable,
    input wire [15:0] write_address,
    input wire [7:0] write_data,
    input wire [15:0] read_address,
    output reg [7:0] read_data
);
    (* ram_style = "block" *) reg [7:0] pixels [0:65535];
    always @(posedge clk) begin
        if (write_enable)
            pixels[write_address] <= write_data;
        read_data <= pixels[read_address];
    end
endmodule
