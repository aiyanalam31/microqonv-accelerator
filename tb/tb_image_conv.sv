`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_image_conv ();

    localparam CLK_PERIOD = 40ns;

    initial begin
        $dumpfile("waveform.vcd");
        $dumpvars;
    end

    logic clk;
    logic n_rst;
    logic start;
    logic signed [7:0] activation;
    logic signed [7:0] weight;
    logic data_valid;
    logic [7:0] image_addr;
    logic [3:0] weight_addr;
    logic read_valid;
    logic busy;
    logic done;
    logic output_valid;
    logic [1:0] window_index;
    logic signed [31:0] output_data;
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
        #1;
    end
    endtask

    image_conv DUT (.clk(clk), .n_rst(n_rst), .start(start), .activation(activation), .weight(weight), .data_valid(data_valid), .image_addr(image_addr), .weight_addr(weight_addr), .read_valid(read_valid), .busy(busy), .done(done), .output_valid(output_valid), .window_index(window_index), .output_data(output_data));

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

    function automatic int reference_window (input int index);
        int base;
        int total;
        int activation_value;
        int weight_value;

        base = (index / 2) * 4 + (index % 2);
        total = 0;

        for (int row = 0; row < 3; row++) begin
            for (int col = 0; col < 3; col++) begin
                activation_value = $signed(image_mem[base + row * 4 + col]);
                weight_value = $signed(weight_mem[row * 3 + col]);
                total += activation_value * weight_value;
            end
        end

        return total;
    endfunction

    task automatic start_image;
        @(negedge clk);
        start = 1'b1;
        data_valid = 1'b0;

        @(posedge clk);
        #1;

        check((busy === 1'b1) && (done === 1'b0) && (output_valid === 1'b0) && (window_index === 2'd0), "Start begins image processing");

        @(negedge clk);
        start = 1'b0;
    endtask

    task automatic run_image (
        input logic insert_stalls,
        input logic test_busy_start,
        input string test_name
    );
        int expected [0:3];
        int output_count;
        int pair_count;
        int cycle_count;
        int current_window;
        int current_term;
        int expected_addr;

        logic completed;
        logic previous_output_valid;

        for (int i = 0; i < 4; i++) begin
            expected[i] = reference_window(i);
        end

        output_count = 0;
        pair_count = 0;
        cycle_count = 0;
        completed = 1'b0;
        previous_output_valid = 1'b0;

        $display("\nTEST: %s", test_name);

        start_image;

        while (!completed && (cycle_count < 200)) begin
            @(negedge clk);

            // Periodically withhold data for three cycles.
            if (insert_stalls && ((cycle_count % 7) < 3)) begin
                data_valid = 1'b0;
            end
            else begin
                data_valid = 1'b1;
            end

            // A one-cycle start while processing must be ignored.
            start = test_busy_start && (cycle_count == 5);

            @(posedge clk);

            // Sample the pair being accepted on this edge,
            // before sequential register updates.
            if (read_valid && data_valid) begin
                if (pair_count >= 36) begin
                    $fatal(1, "More than 36 pairs accepted");
                end

                current_window = pair_count / 9;
                current_term   = pair_count % 9;

                expected_addr = (current_window / 2) * 4 + (current_window % 2) + (current_term / 3) * 4 + (current_term % 3);

                check((image_addr === 8'(expected_addr)) && (weight_addr === 4'(current_term)), $sformatf("Accepted pair %0d: image=%0d weight=%0d", pair_count, image_addr, weight_addr));

                pair_count++;
            end

            #1;

            check(!((output_valid === 1'b1) && (previous_output_valid === 1'b1)), "Output-valid pulse is one cycle");

            if (output_valid === 1'b1) begin
                if (output_count >= 4) begin
                    $fatal(1, "More than four outputs produced");
                end

                check((window_index === 2'(output_count)) && (output_data === expected[output_count]) && (busy === 1'b1) && (done === 1'b0), $sformatf("Output %0d: expected %0d, got %0d", output_count, expected[output_count], output_data));

                check(pair_count == (output_count + 1) * 9, "Output follows exactly nine terms");

                output_count++;
            end

            if (done === 1'b1) begin
                check((output_count == 4) && (pair_count == 36) && (busy === 1'b0) && (output_valid === 1'b0) && (read_valid === 1'b0), "Done follows all four outputs");

                completed = 1'b1;
            end
            else begin
                check(busy === 1'b1, "Busy remains asserted until finish");
            end

            previous_output_valid = output_valid;
            cycle_count++;
        end

        check(completed, "Image completed before timeout");

        @(negedge clk);
        start = 1'b0;
        data_valid = 1'b0;

        // Check completion pulse ends and no extra outputs occur.
        repeat (3) begin
            @(posedge clk);
            #1;

            check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0) && (read_valid === 1'b0) && (window_index === 2'd3) && (output_data === expected[3]), "Idle holds final result without extra outputs");
        end
    endtask

    initial begin
       checks = 0;
       n_rst = 1'b1;
       start = 1'b0;
       data_valid = 1'b0;

       for (int i = 0; i < 16; i++) begin
        image_mem[i] = 8'(i+1);
       end

       for (int i = 0; i < 9; i++) begin
        weight_mem[i] = 8'sd1;
       end

       reset_dut;

       // Sanity-check the reference against known results.
        check((reference_window(0) == 54) && (reference_window(1) == 63) && (reference_window(2) == 90) && (reference_window(3) == 99), "Reference matches known all-ones results");

        run_image(0, 0, "All-ones kernel");
        run_image(1, 1, "Input stalls and start while busy");

        // Mixed-sign weights.
        for (int i = 0; i < 9; i++) begin
            if ((i % 2) == 0) begin
                weight_mem[i] = 8'sd1;
            end
            else begin
                weight_mem[i] = -8'sd1;
            end
        end

        run_image(1, 0, "Mixed-sign kernel");

        // Negative activations and positive weights.
        for (int i = 0; i < 16; i++) begin
            image_mem[i] = -8'(i + 1);
        end

        for (int i = 0; i < 9; i++) begin
            weight_mem[i] = 8'sd2;
        end

        run_image(0, 0, "Negative activation values");

        // Begin another image and reset after three accepted pairs.
        start_image;

        @(negedge clk);
        data_valid = 1'b1;

        repeat (3) begin
            @(posedge clk);
            #1;
        end

        check(busy === 1'b1, "Processing before reset");

        @(negedge clk);
        data_valid = 1'b0;

        #2;
        n_rst = 1'b0;
        #1;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0) && (read_valid === 1'b0) && (window_index === 2'd0) && (output_data === 32'sd0), "Asynchronous reset aborts image processing");

        @(negedge clk);
        n_rst = 1'b1;

        // Restore the original image and kernel.
        for (int i = 0; i < 16; i++) begin
            image_mem[i] = 8'(i + 1);
        end

        for (int i = 0; i < 9; i++) begin
            weight_mem[i] = 8'sd1;
        end

        run_image(1, 0, "Restart after reset");

        $display("\nAll %0d checks passed.", checks);

        $finish;
    end
endmodule

/* verilator coverage_on */

