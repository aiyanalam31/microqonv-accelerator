`timescale 1ns / 10ps

module microqonv_top (
    input logic clk,
    input logic n_rst,
    input logic start,
    input logic load_valid,
    input logic load_weight,
    input logic [3:0] load_addr,
    input logic signed [7:0] load_data,
    output logic output_valid,
    output logic busy,
    output logic signed [31:0] output_data,
    output logic [1:0] window_index
);
    logic buffer_load_valid;
    logic signed [7:0] activation;
    logic signed [7:0] weight;
    logic [7:0] image_addr;
    logic [3:0] weight_addr;
    logic read_valid;

    assign buffer_load_valid = load_valid & !busy;

    microqonv_buffer BUFFER(.clk(clk), .n_rst(n_rst), .load_valid(buffer_load_valid), .load_weight(load_weight), .load_addr(load_addr), .load_data(load_data), .image_addr(image_addr), .weight_addr(weight_addr), .activation(activation), .weight(weight));
    image_conv CONV(.clk(clk), .n_rst(n_rst), .start(start), .activation(activation), .weight(weight), .data_valid(read_valid), .image_addr(image_addr), .weight_addr(weight_addr), .read_valid(read_valid), .busy(busy), .done(done), .output_valid(output_valid), .window_index(window_index), .output_data(output_data));

endmodule