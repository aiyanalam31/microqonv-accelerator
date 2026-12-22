module conv_engine #(
    parameter int NUM_TERMS = 9
) (
    input logic clk,
    input logic n_rst,
    input logic start,
    input logic input_valid,
    input logic signed [7:0] activation,
    input logic signed [7:0] weight,
    output logic busy,
    output logic done,
    output logic signed [31:0] result
);

    localparam int COUNT_WIDTH = (NUM_TERMS > 1) ? $clog2(NUM_TERMS) : 1;
    localparam logic [COUNT_WIDTH-1:0] LAST_TERM = COUNT_WIDTH'($unsigned(NUM_TERMS - 1));
    logic [COUNT_WIDTH-1:0] term_count;
    logic [COUNT_WIDTH-1:0] term_count_next;
    logic busy_next;
    logic done_next;
    logic mac_clear;
    logic mac_enable;

    assign mac_clear = start && !busy;
    assign mac_enable = input_valid && busy;

    quant_mac MAC (.clk(clk), .n_rst(n_rst), .clear(mac_clear), .enable(mac_enable), .activation (activation), .weight(weight), .result(result));

    always_comb begin
        if (!busy) begin
            if (start) begin
                term_count_next = '0;
            end
            else begin
                term_count_next = term_count;
            end
        end
        else if (input_valid) begin
            if (term_count == LAST_TERM) begin
                term_count_next = '0;
            end
            else begin
                term_count_next = term_count + 1'b1;
            end
        end
        else begin
            term_count_next = term_count;
        end
    end

    always_comb begin
        if (!busy) begin
            if (start) begin
                busy_next = 1'b1;
            end
            else begin
                busy_next = 1'b0;
            end
        end
        else if (input_valid && (term_count == LAST_TERM)) begin
            busy_next = 1'b0;
        end
        else begin
            busy_next = 1'b1;
        end
    end

    always_comb begin
        if (busy && input_valid && (term_count == LAST_TERM)) begin
            done_next = 1'b1;
        end
        else begin
            done_next = 1'b0;
        end
    end

    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            busy <= 1'b0;
        end
        else begin
            busy <= busy_next;
        end
    end

    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            done <= 1'b0;
        end
        else begin
            done <= done_next;
        end
    end

endmodule