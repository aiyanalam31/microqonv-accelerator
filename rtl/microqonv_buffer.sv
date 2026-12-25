`timescale 1ns / 10ps

module microqonv_buffer (
    input logic clk,
    input logic n_rst,
    input logic load_valid,
    input logic load_weight,
    input logic [3:0] load_addr,
    input logic signed [7:0] load_data,
    input logic [7:0] image_addr,
    input logic [3:0] weight_addr,
    output logic signed [7:0] activation,
    output logic signed [7:0] weight
);
    logic [15:0] activation_we;
    logic [8:0] weight_we;
    logic signed [7:0] activation_mem [0:15];
    logic signed [7:0] weight_mem [0:8];

    // Activation write-enable decoder
    always_comb begin
        for (int i = 0; i < 16; i++) begin
            if (load_valid && !load_weight && (load_addr == 4'($unsigned(i)))) begin
                activation_we[i] = 1'b1;
            end
            else begin
                activation_we[i] = 1'b0;
            end
        end
    end

    // Weight write-enable decoder
    always_comb begin
        for (int i = 0; i < 9; i++) begin
            if (load_valid && load_weight && (load_addr == 4'($unsigned(i)))) begin
                weight_we[i] = 1'b1;
            end
            else begin
                weight_we[i] = 1'b0;
            end
        end
    end

    // 16 enabled activation registers
    generate
        for (genvar i = 0; i < 16; i++) begin : GEN_ACTIVATION
            always_ff @(posedge clk, negedge n_rst) begin
                if (!n_rst) begin
                    activation_mem[i] <= '0;
                end
                else if (activation_we[i]) begin
                    activation_mem[i] <= load_data;
                end
            end
        end
    endgenerate

    // 9 enabled weight registers
    generate
        for (genvar i = 0; i < 9; i++) begin
            always_ff @(posedge clk, negedge n_rst) begin
                if (!n_rst) begin
                    weight_mem[i] <= '0;
                end
                else if (weight_we[i]) begin
                    weight_mem[i] <= load_data;
                end
            end
        end
    endgenerate

    // Combinational activation read selection
    always_comb begin
        if (image_addr < 8'd16) begin
            activation = activation_mem[image_addr];
        end
        else begin
            activation = '0;
        end
    end

    // Combinational weight read selection
    always_comb begin
        if (weight_addr < 4'd9) begin
            weight = weight_mem[weight_addr];
        end
        else begin
            weight = '0;
        end
    end

endmodule