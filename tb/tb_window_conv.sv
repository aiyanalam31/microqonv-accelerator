`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_window_conv ();

    localparam CLK_PERIOD = 10ns;

    initial begin
        $dumpfile("waveform.vcd");
        $dumpvars;
    end

    logic clk;
    logic n_rst;
    logic start;
    logic [7:0] base_addr;
    logic signed [7:0] activation;
    logic signed [7:0] weight;
    logic data_valid;
    logic [7:0] image_addr;
    logic [3:0] weight_addr;
    logic read_valid;
    logic busy;
    logic done;
    logic signed [31:0] result;
    logic signed [7:0] image_mem [0:15];
    logic signed [7:0] weight_mem [0:8];

    int checks;

    // clockgen
    always begin
        clk = 0;
        #(CLK_PERIOD / 2.0);
        clk = 1;
        #(CLK_PERIOD / 2.0);
    end

    task reset_dut;
    begin
        n_rst = 0;
        @(posedge clk);
        @(posedge clk);
        @(negedge clk);
        n_rst = 1;
        @(posedge clk);
        @(posedge clk);
    end
    endtask

    window_conv DUT (.clk(clk), .n_rst(n_rst), .start(start), .base_addr(base_addr), .activation(activation), .weight(weight), .data_valid(data_valid), .image_addr(image_addr), .weight_addr(weight_addr), .read_valid(read_valid), .busy(busy), .done(done), .result(result));

    // Combinational memory reads

    always_comb begin
        activation = '0;
        weight = '0;

        if (read_valid) begin
            if (image_addr < 8'd16) begin
                activation = image_mem[image_addr];
            end

            if (weight_addr < 4'd9) begin
                weight = weight_mem[weight_addr];
            end
        end
    end

    task automatic check (
        input logic condition,
        input string test_name
    );
    begin
        checks++;

        if (condition !== 1'b1) begin
            $fatal(1, "FAIL: %s", test_name);
        end

        $display("PASS: %s", test_name);
    end
    endtask

    task automatic start_window(
        input int window_base
    );
    begin
        @(negedge clk);
        start = 1'b1;
        data_valid = 1'b0;
        base_addr = 8'(window_base);

        @(posedge clk);
        #1;

        check((busy === 1'b1) && (read_valid === 1'b1) && (done === 1'b0) && (result === 32'sd0), "Start initializes computation");

        @(negedge clk);
        start = 1'b0;
    end
    endtask

    task automatic run_window(
        input int window_base,
        input int expected_final,
        input logic insert_pauses
    );
    begin
        int expected_addr;
        int partial_sum;
        int activation_value;
        int weight_value;

        partial_sum = 0;
        start_window(window_base);

        for (int i = 0; i < 9; i++) begin
            expected_addr = window_base + (i / 3) * 4 + (i % 3);

            check((read_valid === 1'b1) && (image_addr === 8'(expected_addr)) && (weight_addr === 4'(i)), $sformatf("Term %0d addresses", i));

            if (insert_pauses && (i == 3)) begin
                repeat (2) begin
                    @(negedge clk);
                    data_valid = 1'b0;

                    @(posedge clk);
                    #1;

                    check((busy === 1'b1) && (done === 1'b0) && (read_valid === 1'b1) && (image_addr === 8'(expected_addr)) && (weight_addr === 4'(i)) && (result === partial_sum), "Pause holds addresses and partial sum");
                end
            end

            // Reference uses expected indices, indpendently of the address outputs from the DUT.
            activation_value = $signed(image_mem[expected_addr]);
            weight_value = $signed(weight_mem[i]);

            partial_sum = partial_sum + activation_value * weight_value;

            @(negedge clk);
            data_valid = 1'b1;

            @(posedge clk);
            #1;

            check((result === partial_sum), $sformatf("Term %0d partial sum: expected %0d, got %0d", i, partial_sum, result));

            if (i < 8) begin
                check((busy === 1'b1) && (done === 1'b0) && (read_valid === 1'b1), "Computation remains active");
            end
            else begin
                check((busy === 1'b0) && (done === 1'b1) && (read_valid === 1'b0), "Ninth pair completes computation");
            end

            @(negedge clk);
            data_valid = 1'b0;
        end

        check(result === expected_final, $sformatf("Window base %0d: expected %0d, got %0d", window_base, expected_final, result));
        
        // Valid input while idle must not change the result
        data_valid = 1'b1;

        @(posedge clk);
        #1;

        check((busy === 1'b0) && (done === 1'b0) && (read_valid === 1'b0) && (result === expected_final), "Done pulse ends and result holds");

        @(negedge clk);
        data_valid = 1'b0;
    end
    endtask

    initial begin
        checks = 0;
        n_rst = 1'b1;
        start = 1'b0;
        base_addr = '0;
        data_valid = 1'b0;

        // Image values 1 through 16, stored row by row
        for (int i = 0; i < 16; i++) begin
            image_mem[i] = 8'(i + 1);
        end

        for (int i = 0; i < 9; i++) begin
            weight_mem[i] = 8'sd1;
        end

        reset_dut;

        check((busy === 1'b0) && (done === 1'b0) && (read_valid === 1'b0) && (result === 32'sd0), "Idle after reset");

        // All four windows with an all-ones kernel.

        run_window(0, 54, 1'b0);
        run_window(1, 63, 1'b0);
        run_window(4, 90, 1'b0);
        run_window(5, 99, 1'b1);

        // Mixed-sign kernel:
        //  1  -1  1
        // -1   1 -1
        //  1  -1  1

        for (int i = 0; i < 9; i++) begin
            if ((i % 2) == 0) begin
                weight_mem[i] = 8'sd1;
            end
            else begin
                weight_mem[i] = -8'sd1;
            end
        end

        run_window(0, 6, 1'b1);

        // Negative final result
        for (int i = 0; i < 9; i++) begin
            weight_mem[i] = -8'sd2;
        end

        run_window(0, -108, 1'b0);

        // Reset during an active computation
        for (int i = 0; i < 9; i++) begin
            weight_mem[i] = 8'sd1;
        end

        start_window(0);

        @(negedge clk);
        data_valid = 1'b1;

        @(posedge clk);
        #1;

        check((busy === 1'b1) && (result === 32'sd1), "First product accumulated before reset");

        @(negedge clk);
        data_valid = 1'b0;

        // Reset between clock edges to check asynchronous behavior
        #2;
        n_rst = 1'b0;
        #1;

        check((busy === 1'b0) && (done === 1'b0) && (read_valid === 1'b0) && (result === 32'sd0), "Asynchronous reset aborts computation");

        @(negedge clk);
        n_rst = 1'b1;

        run_window(5, 99, 1'b1);

        $display("All %0d checks passed.", checks);

        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Testbench timed out");
    end
endmodule

/* verilator coverage_on */

