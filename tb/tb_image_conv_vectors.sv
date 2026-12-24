`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_image_conv_vectors;

    localparam time CLK_PERIOD = 40ns;
    localparam int MAX_CASES = 1024;

    logic clk;
    logic n_rst;
    logic start;
    logic data_valid;

    logic signed [7:0] activation;
    logic signed [7:0] weight;

    logic [7:0] image_addr;
    logic [3:0] weight_addr;
    logic read_valid;
    logic busy;
    logic done;
    logic output_valid;
    logic [1:0] window_index;
    logic signed [31:0] output_data;

    logic [31:0] case_count_mem [0:0];

    logic signed [7:0] images [0:MAX_CASES*16-1];
    logic signed [7:0] weights [0:MAX_CASES*9-1];
    logic signed [31:0] expected [0:MAX_CASES*4-1];

    int case_count;
    int current_case;
    int checked_outputs;

    string vector_dir;

    initial clk = 1'b0;
    always #(CLK_PERIOD / 2) clk = ~clk;

    image_conv DUT (
        .clk         (clk),
        .n_rst       (n_rst),
        .start       (start),
        .activation  (activation),
        .weight      (weight),
        .data_valid  (data_valid),
        .image_addr  (image_addr),
        .weight_addr(weight_addr),
        .read_valid  (read_valid),
        .busy        (busy),
        .done        (done),
        .output_valid(output_valid),
        .window_index(window_index),
        .output_data (output_data)
    );

    // Each case occupies 16 image words and 9 weight words.
    always_comb begin
        activation = '0;
        weight     = '0;

        if (read_valid) begin
            if (image_addr < 8'd16)
                activation = images[current_case * 16 + image_addr];

            if (weight_addr < 4'd9)
                weight = weights[current_case * 9 + weight_addr];
        end
    end

    task automatic reset_dut;
        @(negedge clk);
        start      = 1'b0;
        data_valid = 1'b0;
        n_rst      = 1'b0;

        repeat (2) @(posedge clk);

        @(negedge clk);
        n_rst = 1'b1;

        @(posedge clk);
        #1;

        if ((busy !== 1'b0) ||
            (done !== 1'b0) ||
            (output_valid !== 1'b0)) begin
            $fatal(1, "Reset failed");
        end
    endtask

    task automatic run_case(input int case_id);
        int output_count;
        int pair_count;
        int cycles;
        logic completed;
        logic previous_output_valid;
        logic signed [31:0] expected_value;

        output_count          = 0;
        pair_count            = 0;
        cycles                = 0;
        completed             = 1'b0;
        previous_output_valid = 1'b0;

        @(negedge clk);
        current_case = case_id;
        start        = 1'b1;
        data_valid   = 1'b0;

        @(posedge clk);
        #1;

        if (busy !== 1'b1)
            $fatal(1, "Case %0d: start not accepted", case_id);

        @(negedge clk);
        start = 1'b0;

        while (!completed && (cycles < 200)) begin
            @(negedge clk);

            // Even cases stream continuously.
            // Odd cases insert repeatable input stalls.
            data_valid =
                ((case_id % 2) == 0) ||
                ((cycles % 7) >= 3);

            @(posedge clk);

            // Count pairs accepted before sequential updates.
            if (read_valid && data_valid)
                pair_count++;

            #1;

            if ((output_valid !== 1'b0) &&
                (output_valid !== 1'b1)) begin
                $fatal(1, "Case %0d: output_valid is unknown", case_id);
            end

            if (output_valid && previous_output_valid)
                $fatal(1, "Case %0d: output_valid exceeds one cycle",
                       case_id);

            if (output_valid) begin
                if (output_count >= 4)
                    $fatal(1, "Case %0d: extra output", case_id);

                expected_value =
                    expected[case_id * 4 + output_count];

                if (window_index !== 2'(output_count)) begin
                    $fatal(1,
                        "Case %0d: expected index %0d, got %0d",
                        case_id, output_count, window_index
                    );
                end

                if (output_data !== expected_value) begin
                    $fatal(1,
                        "Case %0d output %0d: expected %0d, got %0d",
                        case_id, output_count,
                        expected_value, output_data
                    );
                end

                if (pair_count != (output_count + 1) * 9) begin
                    $fatal(1,
                        "Case %0d output %0d: incorrect pair count %0d",
                        case_id, output_count, pair_count
                    );
                end

                output_count++;
                checked_outputs++;
            end

            if (done === 1'b1) begin
                if ((output_count != 4) ||
                    (pair_count != 36) ||
                    (busy !== 1'b0) ||
                    (output_valid !== 1'b0)) begin
                    $fatal(1, "Case %0d: incorrect completion",
                           case_id);
                end

                completed = 1'b1;
            end
            else if (busy !== 1'b1) begin
                $fatal(1, "Case %0d: busy dropped before done",
                       case_id);
            end

            previous_output_valid = output_valid;
            cycles++;
        end

        if (!completed)
            $fatal(1, "Case %0d: timed out", case_id);

        @(negedge clk);
        data_valid = 1'b0;

        // FINISH must return to IDLE without extra output.
        repeat (2) begin
            @(posedge clk);
            #1;

            if ((busy !== 1'b0) ||
                (done !== 1'b0) ||
                (output_valid !== 1'b0) ||
                (read_valid !== 1'b0)) begin
                $fatal(1, "Case %0d: incorrect idle behavior",
                       case_id);
            end
        end

        $display("PASS: Case %0d, four outputs match Python",
                 case_id);
    endtask

    initial begin
        n_rst          = 1'b1;
        start          = 1'b0;
        data_valid     = 1'b0;
        current_case   = 0;
        checked_outputs = 0;

        // Override with +VECTORS=/path/to/vectors if needed.
        if (!$value$plusargs("VECTORS=%s", vector_dir))
            vector_dir = "vectors";

        $readmemh(
            {vector_dir, "/case_count.hex"},
            case_count_mem
        );

        if ((^case_count_mem[0]) === 1'bx)
            $fatal(1, "Could not read case count");

        case_count = int'(case_count_mem[0]);

        if ((case_count < 1) || (case_count > MAX_CASES))
            $fatal(1, "Invalid case count: %0d", case_count);

        $readmemh(
            {vector_dir, "/images.hex"},
            images, 0, case_count * 16 - 1
        );

        $readmemh(
            {vector_dir, "/weights.hex"},
            weights, 0, case_count * 9 - 1
        );

        $readmemh(
            {vector_dir, "/expected.hex"},
            expected, 0, case_count * 4 - 1
        );

        // Detect missing or incompletely loaded vector files.
        for (int i = 0; i < case_count * 16; i++)
            if ((^images[i]) === 1'bx)
                $fatal(1, "Missing image word %0d", i);

        for (int i = 0; i < case_count * 9; i++)
            if ((^weights[i]) === 1'bx)
                $fatal(1, "Missing weight word %0d", i);

        for (int i = 0; i < case_count * 4; i++)
            if ((^expected[i]) === 1'bx)
                $fatal(1, "Missing expected word %0d", i);

        reset_dut;

        for (int i = 0; i < case_count; i++)
            run_case(i);

        $display(
            "All %0d cases passed; %0d outputs matched Python.",
            case_count, checked_outputs
        );

        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "Global testbench timeout");
    end

endmodule

/* verilator coverage_on */