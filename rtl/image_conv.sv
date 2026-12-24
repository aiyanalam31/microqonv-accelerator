`timescale 1ns / 10ps

module image_conv (
    input logic clk,
    input logic n_rst,
    input logic start,
    input logic signed [7:0] activation,
    input logic signed [7:0] weight,
    input logic data_valid,
    output logic [7:0] image_addr,
    output logic [3:0] weight_addr,
    output logic read_valid,
    output logic busy,
    output logic done,
    output logic output_valid,
    output logic [1:0] window_index,
    output logic signed [31:0] output_data
);
    typedef enum logic [2:0] {
        IDLE,
        LAUNCH,
        WAIT_RESULT,
        EMIT,
        FINISH
    } state_t;

    state_t state, next_state;

    logic [1:0] window_index_next;
    logic signed [31:0] output_data_next;
    logic signed [31:0] window_result;
    logic [7:0] window_base;
    logic window_start;
    logic window_done;

    // FSM Next-State Logic
    always_comb begin
        next_state = state;

        case (state)
            IDLE: begin
                if (start) begin
                    next_state = LAUNCH;
                end
            end

            LAUNCH: begin
                next_state = WAIT_RESULT;
            end

            WAIT_RESULT: begin
                if (window_done) begin
                    next_state = EMIT;
                end
            end

            EMIT: begin
                if (window_index == 2'd3) begin
                    next_state = FINISH;
                end
                else begin
                    next_state = LAUNCH;
                end
            end

            FINISH: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase

    end

    // Moore FSM Output Logic
    always_comb begin
        busy = 1'b0;
        window_start = 1'b0;
        output_valid = 1'b0;
        done = 1'b0;

        case (state)
            LAUNCH: begin
                busy = 1'b1;
                window_start = 1'b1;
            end

            WAIT_RESULT: begin
                busy = 1'b1;
            end

            EMIT: begin
                busy = 1'b1;
                output_valid = 1'b1;
            end

            FINISH: begin
                done = 1'b1;
            end

            default: begin
                busy = 1'b0;
                window_start = 1'b0;
                output_valid = 1'b0;
                done = 1'b0;
            end
        endcase
    end

    // Window-Index Input Logic
    always_comb begin
        if ((state == IDLE) && start) begin
            window_index_next = '0;
        end
        else if ((state == EMIT) && (window_index != 2'd3)) begin
            window_index_next = window_index + 2'd1;
        end
        else begin
            window_index_next = window_index;
        end
    end

    // Window base-address logic
    // Fixed 4x4 image, 3x3 kernel, stride=1, padding=0
    always_comb begin
        case (window_index)
            2'd0: window_base = 8'd0;
            2'd1: window_base = 8'd1;
            2'd2: window_base = 8'd4;
            2'd3: window_base = 8'd5;
            default: window_base = 8'd0;
        endcase
    end

    // Result-capture input logic
    always_comb begin
        if ((state == WAIT_RESULT) && window_done) begin
            output_data_next = window_result;
        end
        else begin
            output_data_next = output_data;
        end
    end

    // State register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            state <= IDLE;
        end
        else begin
            state <= next_state;
        end
    end

    // Window-index register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            window_index <= '0;
        end
        else begin
            window_index <= window_index_next;
        end
    end

    // Output-data register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            output_data <= '0;
        end
        else begin
            output_data <= output_data_next;
        end
    end

    window_conv #(.IMAGE_WIDTH(4), .ADDR_WIDTH(8)) WINDOW (.clk(clk), .n_rst(n_rst), .start(window_start), .base_addr(window_base), .activation(activation), .weight(weight), .data_valid(data_valid), .image_addr(image_addr), .weight_addr(weight_addr), .read_valid(read_valid), .busy(), .done(window_done), .result(window_result));

endmodule

