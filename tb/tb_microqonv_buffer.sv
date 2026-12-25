`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_microqonv_buffer ();

    localparam CLK_PERIOD = 40ns;

    initial begin
        $dumpfile("waveform.vcd");
        $dumpvars;
    end

    logic clk;
    logic n_rst;
    logic load_valid;
    logic load_weight;
    logic [3:0] load_addr;
    logic signed [7:0] load_data;
    logic [7:0] image_addr;
    logic [3:0] weight_addr;
    logic signed [7:0] activation;
    logic signed [7:0] weight;
    logic signed [7:0] expected_activation [0:15];
    logic signed [7:0] expected_weight [0:8];
    int checks;

    // clockgen
    always begin
        clk = 0;
        #(CLK_PERIOD / 2.0);
        clk = 1;
        #(CLK_PERIOD / 2.0);
    end

    microqonv_buffer DUT (.clk(clk), .n_rst(n_rst), .load_valid(load_valid), .load_weight(load_weight), .load_addr(load_addr), .load_data(load_data), .image_addr(image_addr), .weight_addr(weight_addr), .activation(activation), .weight(weight));

    task automatic check_value(
        input logic signed [7:0] actual,
        input logic signed [7:0] expected,
        input string test_name
    );
        checks++;

        if (actual !== expected) begin
            $fatal(1, "%s: expected %0d, got %0d", test_name, expected, actual);
        end

        $display("PASS: %s | value=%0d", test_name, actual);
    endtask

    task automatic write_operand(
        input logic valid_value,
        input logic weight_bank,
        input logic [3:0] address,
        input logic signed [7:0] value
    );
        @(negedge clk);
        load_valid = valid_value;
        load_weight = weight_bank;
        load_addr = address;
        load_data = value;

        @(posedge clk);

        // Independent model of accepted writes.
        if (valid_value) begin
            if (!weight_bank) begin
                expected_activation[address] = value;
            end
            else if (address < 4'd9) begin
                expected_weight[address] = value;
            end
        end

        #2;

        @(negedge clk);
        load_valid = 1'b0;
    endtask

    task automatic check_activation(
        input logic [7:0] address,
        input logic signed [7:0] expected
    );
        @(negedge clk);
        image_addr = address;

        // Allow combinational read logic to settle.
        #10;

        check_value(activation, expected, $sformatf("Activation address %0d", address));
    endtask

    task automatic check_weight(
        input logic [3:0] address,
        input logic signed [7:0] expected
    );
        @(negedge clk);
        weight_addr = address;

        #10;

        check_value(weight, expected, $sformatf("Weight address %0d", address));
    endtask

    task automatic check_all;
        for (int i = 0; i < 16; i++)
            check_activation(8'(i), expected_activation[i]);

        for (int i = 0; i < 9; i++)
            check_weight(4'(i), expected_weight[i]);
    endtask

    initial begin
        checks = 0;
        n_rst = 1'b0;
        load_valid = 1'b0;
        load_weight = 1'b0;
        load_addr = '0;
        load_data = '0;

        // Out-of-range reads return zero even before loading.
        image_addr = 8'd255;
        weight_addr = 4'd15;

        // Hold reset through two rising edges
        repeat (2) @(posedge clk);

        // Release reset away from the sampling edge
        @(negedge clk);
        n_rst = 1'b1;

        // Match the reference model to the reset storage
        for (int i = 0; i < 16; i++) begin
            expected_activation[i] = '0;
        end

        for (int i = 0; i < 9; i++) begin
            expected_weight[i] = '0;
        end

        #10;
        check_value(activation, 8'sd0, "Invalid activation read before loading");
        check_value(weight, 8'sd0, "Invalid weight read before loading");

        // Initialize every location through the public interface.
        // Activation pattern includes both -128 and +127.
        for (int i = 0; i < 16; i++) begin
            write_operand(1'b1, 1'b0, 4'(i), 8'(i * 17 - 128));
        end

        for (int i = 0; i < 9; i++) begin
            write_operand(1'b1, 1'b1, 4'(i), 8'(127 - i * 31));
        end

        check_all;

        // Disabled writes must change neither bank.
        write_operand(1'b0, 1'b0, 4'd3, 8'sd42);
        write_operand(1'b0, 1'b1, 4'd4, -8'sd42);

        check_all;

        // Invalid weight addresses must not change either bank.
        for (int i = 9; i < 16; i++)
            write_operand(1'b1, 1'b1, 4'(i), 8'sd99);

        check_all;

        // Rewrite every activation individually.
        // Check all locations after each write to catch
        // incorrect decoding and unintended bank changes.
        for (int i = 0; i < 16; i++) begin
            write_operand(1'b1, 1'b0, 4'(i), 8'(100 - i * 11));

            check_all;
        end

        // Rewrite every weight individually.
        for (int i = 0; i < 9; i++) begin
            write_operand(1'b1, 1'b1, 4'(i), 8'(-100 + i * 23));

            check_all;
        end

        // Verify writes occur at the rising edge,
        // not immediately when load_valid changes.
        @(negedge clk);
        image_addr  = 8'd5;
        load_valid  = 1'b0;

        #10;
        check_value(activation, expected_activation[5], "Original value before synchronous-write test");

        @(negedge clk);
        load_valid = 1'b1;
        load_weight = 1'b0;
        load_addr = 4'd5;
        load_data = -8'sd77;

        #10;
        check_value(activation, expected_activation[5], "Write does not occur before rising edge");

        @(posedge clk);
        expected_activation[5] = -8'sd77;

        #10;
        check_value(activation, expected_activation[5], "Write appears after rising edge");

        @(negedge clk);
        load_valid = 1'b0;

        check_all;

        // Check both read ports simultaneously.
        for (int i = 0; i < 16; i++) begin
            @(negedge clk);
            image_addr = 8'(i);
            weight_addr = 4'(i % 9);

            #10;

            check_value(activation, expected_activation[i], "Simultaneous activation read");

            check_value(weight, expected_weight[i % 9], "Simultaneous weight read");
        end

        // Invalid read addresses return zero.
        check_activation(8'd16, 8'sd0);
        check_activation(8'd31, 8'sd0);
        check_activation(8'd255, 8'sd0);

        for (int i = 9; i < 16; i++)
            check_weight(4'(i), 8'sd0);

        // Stored data must survive idle clock cycles.
        repeat (5) @(posedge clk);

        check_all;

        $display("All %0d buffer checks passed.", checks);

        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Testbench timed out");
    end
    
endmodule

/* verilator coverage_on */