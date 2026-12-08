// Receive-only PS/2 set 2 interface to the Nexys 4 DDR USB HID controller.
module keyboard #(
    parameter integer FRAME_TIMEOUT = 200000,
    parameter integer PREFIX_TIMEOUT = 2000000,
    parameter integer TURN_TICK_CYCLES = 1000000,
    parameter integer TURN_HOLD_TICKS = 65,
    parameter integer TURN_REPEAT_TICKS = 16
)(
    input wire clk, resetn, ps2_clk, ps2_data,
    output wire [5:0] keys,
    output wire [31:0] diagnostics
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] clock_sync = 2'b11, data_sync = 2'b11;
    reg [7:0] clock_samples = 8'hff;
    reg clock_high = 1;
    wire falling = clock_high && !clock_samples;
    reg [3:0] bit_index = 0;
    reg [7:0] code;
    reg parity;
    reg [$clog2(PREFIX_TIMEOUT+1)-1:0] timeout = 0;
    reg extended = 0, releasing = 0;
    reg [3:0] letters = 0, arrows = 0;
    reg space_key = 0, use_key = 0;
    reg [$clog2(TURN_TICK_CYCLES+1)-1:0] turn_tick = 0;
    reg [$clog2(TURN_HOLD_TICKS+1)-1:0] left_lease = 0, right_lease = 0;
    reg [9:0] good_frames = 0, bad_frames = 0;
    reg [7:0] last_code = 0;
    assign diagnostics = {2'b00, clock_sync[1], data_sync[1], bad_frames, good_frames, last_code};
    assign keys = {use_key, space_key, letters | arrows};

    always @(posedge clk) begin
        clock_sync <= {clock_sync[0], ps2_clk};
        data_sync <= {data_sync[0], ps2_data};
        clock_samples <= {clock_samples[6:0], clock_sync[1]};
        if (&clock_samples) clock_high <= 1;
        if (falling) clock_high <= 0;

        if (!resetn) begin
            turn_tick <= 0;
            left_lease <= 0;
            right_lease <= 0;
        end else if (turn_tick == TURN_TICK_CYCLES - 1) begin
            turn_tick <= 0;
            if (left_lease != 0) left_lease <= left_lease - 1'b1;
            if (right_lease != 0) right_lease <= right_lease - 1'b1;
            if (left_lease == 1) begin
                letters[2] <= 0;
                arrows[2] <= 0;
            end
            if (right_lease == 1) begin
                letters[3] <= 0;
                arrows[3] <= 0;
            end
        end else begin
            turn_tick <= turn_tick + 1'b1;
        end

        if (!resetn) begin
            bit_index <= 0;
            timeout <= 0;
            good_frames <= 0;
            bad_frames <= 0;
            last_code <= 0;
            extended <= 0;
            releasing <= 0;
            letters <= 0;
            arrows <= 0;
            space_key <= 0;
            use_key <= 0;
        end else if (falling) begin
            timeout <= 0;
            if (bit_index == 0) begin
                if (!data_sync[1]) bit_index <= 1;
            end else if (bit_index <= 8) begin
                code <= {data_sync[1], code[7:1]};
                bit_index <= bit_index + 1'b1;
            end else if (bit_index == 9) begin
                parity <= data_sync[1];
                bit_index <= 10;
            end else begin
                bit_index <= 0;
                if (!data_sync[1] || !(^{parity, code})) begin
                    bad_frames <= bad_frames + 1'b1;
                    // A damaged release packet must not leave movement held.
                    extended <= 0;
                    releasing <= 0;
                    letters <= 0;
                    arrows <= 0;
                    space_key <= 0;
                    use_key <= 0;
                end else begin
                    good_frames <= good_frames + 1'b1;
                    last_code <= code;
                end
                if (data_sync[1] && (^{parity, code})) begin
                    if (code == 8'he0) begin
                        extended <= 1;
                    end else if (code == 8'hf0) begin
                        releasing <= 1;
                    end else begin
                        extended <= 0;
                        releasing <= 0;
                        if (code == 8'haa || (!extended && code == 8'h76)) begin
                            letters <= 0;
                            arrows <= 0;
                            space_key <= 0;
                            use_key <= 0;
                        end else if (extended) begin
                            case (code)
                                8'h75: arrows[0] <= !releasing;
                                8'h72: arrows[1] <= !releasing;
                                8'h6b: begin
                                    arrows[2] <= !releasing;
                                    if (!releasing)
                                        left_lease <= arrows[2] ? TURN_REPEAT_TICKS : TURN_HOLD_TICKS;
                                end
                                8'h74: begin
                                    arrows[3] <= !releasing;
                                    if (!releasing)
                                        right_lease <= arrows[3] ? TURN_REPEAT_TICKS : TURN_HOLD_TICKS;
                                end
                            endcase
                        end else begin
                            case (code)
                                8'h1d: letters[0] <= !releasing;
                                8'h1b: letters[1] <= !releasing;
                                8'h1c: begin
                                    letters[2] <= !releasing;
                                    if (!releasing)
                                        left_lease <= letters[2] ? TURN_REPEAT_TICKS : TURN_HOLD_TICKS;
                                end
                                8'h23: begin
                                    letters[3] <= !releasing;
                                    if (!releasing)
                                        right_lease <= letters[3] ? TURN_REPEAT_TICKS : TURN_HOLD_TICKS;
                                end
                                8'h29: space_key <= !releasing;
                                8'h24: use_key <= !releasing;
                            endcase
                        end
                    end
                end
            end
        end else if (bit_index != 0 || extended || releasing) begin
            if ((bit_index != 0 && timeout == FRAME_TIMEOUT - 1) ||
                (bit_index == 0 && timeout == PREFIX_TIMEOUT - 1)) begin
                bit_index <= 0;
                timeout <= 0;
                extended <= 0;
                releasing <= 0;
                letters <= 0;
                arrows <= 0;
                space_key <= 0;
                use_key <= 0;
            end else begin
                timeout <= timeout + 1'b1;
            end
        end
    end
endmodule
