module window_addr_gen #(
    parameter int unsigned IMAGE_WIDTH = 4,
    parameter int unsigned ADDR_WIDTH  = 8
) (
    input logic clk,
    input logic n_rst,
    input logic start,
    input logic [ADDR_WIDTH-1:0] base_addr,
    input  logic ready,
    output logic valid,
    output logic done,
    output logic [ADDR_WIDTH-1:0] image_addr,
    output logic [3:0] weight_addr
);

    localparam logic [ADDR_WIDTH-1:0] ROW_STRIDE = ADDR_WIDTH'(IMAGE_WIDTH);

    logic [ADDR_WIDTH-1:0] row_base;
    logic [ADDR_WIDTH-1:0] row_base_next;
    logic [1:0] kernel_col;
    logic [1:0] kernel_col_next;
    logic [3:0] weight_addr_next;
    logic valid_next;
    logic done_next;

    // Image-address output logic
    assign image_addr = row_base + {{(ADDR_WIDTH-2){1'b0}}, kernel_col};

    // Row-base input logic
    always_comb begin
        if (!valid) begin
            if (start) begin
                row_base_next = base_addr;
            end 
            else begin
                row_base_next = row_base;
            end
        end
        else if (ready) begin
            if (weight_addr == 4'd8) begin
                row_base_next = row_base;
            end
            else if (kernel_col == 2'd2) begin
                row_base_next = row_base + ROW_STRIDE;
            end
            else begin
                row_base_next = row_base;
            end
        end
        else begin
            row_base_next = row_base;
        end
    end

    // Kernel-column input logic
    always_comb begin
        if (!valid) begin
            if (start) begin
                kernel_col_next = '0;
            end
            else begin
                kernel_col_next = kernel_col;
            end
        end
        else if (ready) begin
            if (weight_addr == 4'd8) begin
                kernel_col_next = kernel_col;
            end
            else if (kernel_col == 2'd2) begin
                kernel_col_next = '0;
            end
            else begin
                kernel_col_next = kernel_col + 2'd1;
            end
        end
        else begin
            kernel_col_next = kernel_col;
        end
    end

    // Weight-address input logic
    always_comb begin
        if (!valid) begin
            if (start) begin
                weight_addr_next = '0;
            end
            else begin
                weight_addr_next = weight_addr;
            end
        end
        else if (ready) begin
            if (weight_addr == 4'd8) begin
                weight_addr_next = weight_addr;
            end
            else begin
                weight_addr_next = weight_addr + 4'd1;
            end
        end
        else begin
            weight_addr_next = weight_addr;
        end
    end

    // Valid input logic
    always_comb begin
        if (!valid) begin
            if (start) begin
                valid_next = 1'b1;
            end
            else begin
                valid_next = 1'b0;
            end
        end
        else if (ready && weight_addr == 4'd8) begin
            valid_next = 1'b0;
        end
        else begin
            valid_next = 1'b1;
        end
    end

    // Done input logic
    always_comb begin
        if (valid && ready && (weight_addr == 4'd8)) begin
            done_next = 1'b1;
        end
        else begin
            done_next = 1'b0;
        end
    end

    // Row-base register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            row_base <= '0;
        end
        else begin
            row_base <= row_base_next;
        end
    end

    // Kernel-column register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            kernel_col <= '0;
        end
        else begin
            kernel_col <= kernel_col_next;
        end
    end

    // Weight-address register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            weight_addr <= '0;
        end
        else begin
            weight_addr <= weight_addr_next;
        end
    end

    // Valid register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            valid <= 1'b0;
        end
        else begin
            valid <= valid_next;
        end
    end

    // Done register
    always_ff @(posedge clk, negedge n_rst) begin
        if (!n_rst) begin
            done <= 1'b0;
        end
        else begin
            done <= done_next;
        end
    end

endmodule