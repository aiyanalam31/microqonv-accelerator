`timescale 1ns / 10ps

module window_conv #(
    // parameters
    parameter int unsigned IMAGE_WIDTH = 4,
    parameter int unsigned ADDR_WIDTH = 8
) (
    input logic clk,
    input logic n_rst,
    input logic start,
    input logic [ADDR_WIDTH-1:0] base_addr,
    input logic signed [7:0] activation,
    input logic signed [7:0] weight,
    input logic data_valid,
    output logic [ADDR_WIDTH-1:0] image_addr,
    output logic [3:0] weight_addr,
    output logic read_valid,
    output logic busy,
    output logic done,
    output logic signed[31:0] result
);
    logic start_accepted;
    logic addr_valid;
    logic engine_busy;
    logic pair_accepted;

    assign start_accepted = start && !engine_busy && !addr_valid;
    assign read_valid = addr_valid && engine_busy;
    assign pair_accepted = read_valid && data_valid;

    assign busy = engine_busy;

    window_addr_gen #(.IMAGE_WIDTH(IMAGE_WIDTH), .ADDR_WIDTH(ADDR_WIDTH)) ADDR_GEN(.clk(clk), .n_rst(n_rst), .start(start_accepted), .base_addr(base_addr), .ready(pair_accepted), .valid(addr_valid), .done(), .image_addr(image_addr), .weight_addr(weight_addr));
    conv_engine #(.NUM_TERMS(9)) ENGINE(.clk(clk), .n_rst(n_rst), .start(start_accepted), .input_valid(pair_accepted), .activation(activation), .weight(weight), .busy(engine_busy), .done(done), .result(result));

endmodule

