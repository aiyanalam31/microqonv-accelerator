`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_microqonv_top ();

    localparam CLK_PERIOD = 40ns;

    initial begin
        $dumpfile("waveform.vcd");
        $dumpvars;
    end

    logic clk;
    logic n_rst;
    logic start;
    logic load_valid;
    logic load_weight;
    logic [3:0] load_addr;
    logic signed [7:0] load_data;
    logic output_valid;
    logic busy;
    logic done;
    logic signed [31:0] output_data;
    logic [1:0] window_index;

    logic signed [7:0] image_model [0:15];
    logic signed [7:0] weight_model [0:8];
    logic signed [31:0] expected [0:3];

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

    task automatic check(
        input logic condition,
        input string test_name
    );
        checks++;

        if (condition !== 1'b1)
            $fatal(1, "FAIL: %s", test_name);

        $display("PASS: %s", test_name);
    endtask

     task automatic write_operand(
        input logic weight_bank,
        input logic [3:0] address,
        input logic signed [7:0] value
    );
        @(negedge clk);
        load_valid = 1'b1;
        load_weight = weight_bank;
        load_addr = address;
        load_data = value;

        @(posedge clk);
        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0), "Loading does not start computation");

        @(negedge clk);
        load_valid = 1'b0;
    endtask

    task automatic load_operands;
        for (int i = 0; i < 16; i++)
            write_operand(1'b0, 4'(i), image_model[i]);

        for (int i = 0; i < 9; i++)
            write_operand(1'b1, 4'(i), weight_model[i]);
    endtask

    // Independent reference: use model indices, not DUT addresses.
    task automatic calculate_expected;
        int base;
        int image_index;
        int activation_value;
        int weight_value;
        int total;

        for (int window = 0; window < 4; window++) begin
            base = (window / 2) * 4 + (window % 2);
            total = 0;

            for (int term = 0; term < 9; term++) begin
                image_index = base + (term / 3) * 4 + (term % 3);
                activation_value = $signed(image_model[image_index]);
                weight_value = $signed(weight_model[term]);

                total += activation_value * weight_value;
            end

            expected[window] = total;
        end
    endtask

    task automatic run_image(
        input logic attempt_busy_writes,
        input string test_name
    );
        int output_count;
        int cycles;
        logic previous_output_valid;
        logic completed;

        output_count = 0;
        cycles = 0;
        previous_output_valid = 1'b0;
        completed = 1'b0;

        @(negedge clk);
        load_valid = 1'b0;
        start = 1'b1;

        @(posedge clk);
        #10;

        check((busy === 1'b1) && (done === 1'b0) && (output_valid === 1'b0), {test_name, ": start accepted"});

        @(negedge clk);
        start = 1'b0;

        while (!completed && (cycles < 200)) begin
            @(negedge clk);

            // Corrupting writes must be blocked throughout computation.
            load_valid = attempt_busy_writes && busy;
            load_weight = (cycles % 2) != 0;
            load_addr = 4'(cycles % 9);
            load_data = -8'sd99;

            @(posedge clk);
            #10;
            cycles++;

            check(!$isunknown({busy, done, output_valid}), {test_name, ": control signals are known"});

            check(!(previous_output_valid && output_valid), {test_name, ": output_valid is a one-cycle pulse"});

            if (output_valid === 1'b1) begin
                check(output_count < 4, {test_name, ": no extra outputs"});

                check(window_index === 2'(output_count), $sformatf("%s: output %0d index", test_name, output_count));

                check(output_data === expected[output_count], $sformatf( "%s: output %0d expected %0d, got %0d", test_name, output_count, expected[output_count], output_data));

                check(busy === 1'b1, {test_name, ": busy during output emission"});

                output_count++;
            end

            if (done === 1'b1) begin
                check((output_count == 4) && (busy === 1'b0) && (output_valid === 1'b0), {test_name, ": completion follows four outputs"});

                completed = 1'b1;
            end
            else begin
                check(busy === 1'b1, {test_name, ": busy until completion"});
            end

            previous_output_valid = output_valid;
        end

        check(completed, {test_name, ": completed before timeout"});

        @(negedge clk);
        load_valid = 1'b0;

        @(posedge clk);
        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0) && (output_data === expected[3]) && (window_index === 2'd3), {test_name, ": done pulse ends and final result holds"});
    endtask

    microqonv_top DUT (.clk(clk), .n_rst(n_rst), .start(start), .load_valid(load_valid), .load_weight(load_weight), .load_addr(load_addr), .load_data(load_data), .output_valid(output_valid), .busy(busy), .done(done), .output_data(output_data), .window_index(window_index));

    initial begin
        checks = 0;
        n_rst = 1'b0;
        start = 1'b0;
        load_valid = 1'b0;
        load_weight = 1'b0;
        load_addr = '0;
        load_data = '0;

        reset_dut;

        // 1. Positive image and all-ones kernel.
        for (int i = 0; i < 16; i++)
            image_model[i] = 8'(i + 1);

        for (int i = 0; i < 9; i++)
            weight_model[i] = 8'sd1;

        calculate_expected;

        check((expected[0] == 54) && (expected[1] == 63) &&(expected[2] == 90) && (expected[3] == 99), "Reference all-ones results");

        load_operands;
        run_image(1'b0, "All-ones kernel");

        // 2. Restart using the stored operands.
        run_image(1'b0, "Restart without reloading");

        // 3. Writes while busy must not alter either bank.
        run_image(1'b1, "Writes while busy ignored");

        // Check that attempted writes did not corrupt later runs.
        run_image(1'b0, "Operands preserved after blocked writes");

        // 4. Mixed-sign weights.
        for (int i = 0; i < 9; i++) begin
            if ((i % 2) == 0) begin
                weight_model[i] = 8'sd1;
            end
            else begin
                weight_model[i] = -8'sd1;
            end
        end

        calculate_expected;
        load_operands;
        run_image(1'b0, "Mixed-sign kernel");

        // 5. Negative activations.
        for (int i = 0; i < 16; i++)
            image_model[i] = 8'(-(i + 1));

        for (int i = 0; i < 9; i++)
            weight_model[i] = 8'sd2;

        calculate_expected;
        load_operands;
        run_image(1'b0, "Negative activations");

        // 6. Signed INT8 boundary operands.
        for (int i = 0; i < 16; i++)
            image_model[i] = 8'sh80;

        for (int i = 0; i < 9; i++)
            weight_model[i] = 8'sh80;

        calculate_expected;
        load_operands;
        run_image(1'b0, "Minimum INT8 operands");

        // 7. Abort an active computation using asynchronous reset.
        @(negedge clk);
        start = 1'b1;

        @(posedge clk);
        #10;
        check(busy === 1'b1, "Start before reset-abort test");

        @(negedge clk);
        start = 1'b0;

        repeat (4) @(posedge clk);

        @(negedge clk);
        #2;
        n_rst = 1'b0;
        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0) && (output_data === 32'sd0) && (window_index === 2'd0), "Asynchronous reset aborts computation");

        @(negedge clk);
        n_rst = 1'b1;

        // Buffer reset should have cleared every operand.
        for (int i = 0; i < 16; i++)
            image_model[i] = '0;

        for (int i = 0; i < 9; i++)
            weight_model[i] = '0;

        calculate_expected;
        run_image(1'b0, "Zero operands after reset");

        // 8. Reload and compute successfully after reset.
        for (int i = 0; i < 16; i++)
            image_model[i] = 8'(i + 1);

        for (int i = 0; i < 9; i++)
            weight_model[i] = 8'sd1;

        calculate_expected;
        load_operands;
        run_image(1'b0, "Reload after reset");

        $display("All %0d top-level checks passed.", checks);

        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Top-level testbench timed out");
    end
endmodule

/* verilator coverage_on */