// Windows keyboard bridge at 115200 baud, 8N1.
module serial_keys #(
    parameter integer CLKS_PER_BIT = 868,
    parameter integer INPUT_TIMEOUT = 10000000
)(
    input wire clk, resetn, serial_rx,
    output reg enabled = 0,
    output wire [5:0] keys,
    input wire mouse_read,
    output wire signed [9:0] mouse_delta,
    output wire [1:0] strafe_keys
);
    localparam integer TIMER_WIDTH = $clog2(CLKS_PER_BIT+1);
    localparam integer AGE_WIDTH = $clog2(INPUT_TIMEOUT+1);
    (* ASYNC_REG = "TRUE" *) reg [1:0] rx_sync = 2'b11;
    reg [TIMER_WIDTH-1:0] timer = 0;
    reg [AGE_WIDTH-1:0] age = 0;
    reg [3:0] bit_index = 0;
    reg [7:0] data;
    reg [5:0] state = 0;
    reg [1:0] strafe = 0;
    assign strafe_keys = age != 0 ? strafe : 2'b0;
    reg signed [9:0] motion = 0;
    wire signed [10:0] motion_sum =
        (mouse_read ? 11'sd0 : $signed({motion[9], motion})) +
        $signed({{5{data[5]}}, data[5:0]});
    assign keys = age != 0 ? state : 6'b0;
    assign mouse_delta = age != 0 ? motion : 10'sd0;

    always @(posedge clk) begin
        rx_sync <= {rx_sync[0], serial_rx};
        if (!resetn) begin
            enabled <= 0;
            timer <= 0;
            age <= 0;
            bit_index <= 0;
            state <= 0;
            strafe <= 0;
            motion <= 0;
        end else begin
            if (age != 0) age <= age - 1'b1;
            if (mouse_read || age <= 1) motion <= 0;
            if (age <= 1) strafe <= 0;
            if (bit_index == 0) begin
                if (!rx_sync[1]) begin
                    timer <= CLKS_PER_BIT / 2 - 1;
                    bit_index <= 1;
                end
            end else if (timer != 0) begin
                timer <= timer - 1'b1;
            end else begin
                timer <= CLKS_PER_BIT - 1;
                bit_index <= bit_index + 1'b1;
                case (bit_index)
                    1: if (rx_sync[1]) bit_index <= 0;
                    10: begin
                        bit_index <= 0;
                        if (rx_sync[1] && data[7:6] == 2'b10) begin
                            enabled <= 1;
                            state <= data[5:0];
                            age <= INPUT_TIMEOUT;
                        end else if (rx_sync[1] && data == 8'h40) begin
                            enabled <= 0;
                            state <= 0;
                            age <= 0;
                            motion <= 0;
                            strafe <= 0;
                        end else if (rx_sync[1] && data[7:2] == 6'b110000 && age > 1) begin
                            strafe <= data[1:0];
                        end else if (rx_sync[1] && data[7:6] == 2'b00 && age > 1) begin
                            // Signed six-bit displacement; zero discards pending motion.
                            if (data == 0) motion <= 0;
                            else if (motion_sum > 511) motion <= 10'sd511;
                            else if (motion_sum < -512) motion <= 10'sh200;
                            else motion <= motion_sum[9:0];
                        end
                    end
                    default: data <= {rx_sync[1], data[7:1]};
                endcase
            end
        end
    end
endmodule
