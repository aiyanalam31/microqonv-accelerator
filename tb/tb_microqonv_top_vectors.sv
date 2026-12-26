`timescale 1ns / 10ps
/* verilator coverage_off */

module tb_microqonv_top_vectors;

    localparam time CLK_PERIOD = 40ns;
    localparam int MAX_CASES = 1024;

    logic clk;
    logic n_rst;
    logic start;
    logic load_valid;
    logic load_weight;
    logic [3:0] load_addr;
    logic signed [7:0] load_data;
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
    int matched_outputs;
    int total_compute_cycles;
    int min_compute_cycles;
    int max_compute_cycles;
    int total_operand_writes;
    
    time first_write_time;
    time last_write_time;
    int case_operand_writes;
    int total_loading_span_cycles;
    int total_handoff_cycles;
    int total_end_to_end_cycles;

    microqonv_top DUT (.clk(clk), .n_rst(n_rst), .start(start), .load_valid(load_valid), .load_weight(load_weight), .load_addr(load_addr), .load_data(load_data), .busy(busy), .done(done), .output_valid(output_valid), .window_index(window_index), .output_data (output_data));

    initial clk = 1'b0;
    always #(CLK_PERIOD / 2) clk = ~clk;

    task reset_dut;
        n_rst = 1'b0;
        @(posedge clk);
        @(posedge clk);
        @(negedge clk);
        n_rst = 1'b1;
        @(posedge clk);
        @(posedge clk);
    endtask

    task automatic check(
        input logic condition,
        input string message
    );
        if (condition !== 1'b1)
            $fatal(1, "%s", message);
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

        // Record clock-edge times, excluding the checking delay.
        if (case_operand_writes == 0)
            first_write_time = $time;

        last_write_time = $time;
        case_operand_writes++;

        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0), "Unexpected computation during operand loading");
        total_operand_writes++;

        @(negedge clk);
        load_valid = 1'b0;
    endtask

    task automatic run_case(input int case_index);
        int output_count;
        int cycles;
        logic completed;
        logic previous_output_valid;
        time start_time;
        time completion_time;
        time sample_edge_time;
        int loading_span_cycles;
        int handoff_cycles;
        int end_to_end_cycles;

        output_count = 0;
        cycles = 0;
        completed = 1'b0;
        previous_output_valid = 1'b0;
        case_operand_writes = 0;
        first_write_time = 0;
        last_write_time = 0;

        // Load this case entirely through the public interface.
        for (int i = 0; i < 16; i++)
            write_operand(1'b0, 4'(i), images[case_index * 16 + i]);

        for (int i = 0; i < 9; i++)
            write_operand(1'b1, 4'(i), weights[case_index * 9 + i]);

        @(negedge clk);
        load_valid = 1'b0;
        start = 1'b1;
        @(posedge clk);
        start_time = $time;
        #10;

        check(
            (busy === 1'b1) &&
            (done === 1'b0) &&
            (output_valid === 1'b0),
            $sformatf("Case %0d: start not accepted", case_index)
        );


        @(negedge clk);
        start = 1'b0;

        while (!completed && (cycles < 200)) begin
            @(posedge clk);
            sample_edge_time = $time;
            #10;
            cycles++;

            check(!$isunknown({busy, done, output_valid}), $sformatf("Case %0d: unknown control signal", case_index));

            check(
                !(previous_output_valid && output_valid),
                $sformatf("Case %0d: output_valid exceeds one cycle", case_index));

            if (output_valid === 1'b1) begin
                check(output_count < 4, $sformatf("Case %0d: extra output", case_index));

                check(
                    window_index === 2'(output_count),
                    $sformatf("Case %0d: expected index %0d, got %0d", case_index, output_count, window_index));

                check(
                    output_data === expected[case_index*4 + output_count],
                    $sformatf("Case %0d output %0d: expected %0d, got %0d", case_index, output_count, expected[case_index*4 + output_count], output_data));

                check(busy === 1'b1, $sformatf("Case %0d: busy low during output", case_index));

                output_count++;
                matched_outputs++;
            end

            if (done === 1'b1) begin
                check((output_count == 4) && (busy === 1'b0) && (output_valid === 1'b0), $sformatf("Case %0d: invalid completion", case_index));
                completion_time = sample_edge_time;
                completed = 1'b1;
            end
            else begin
                check(busy === 1'b1, $sformatf("Case %0d: busy dropped before completion", case_index));
            end

            previous_output_valid = output_valid;
        end

        check(
            completed,
            $sformatf("Case %0d: computation timed out", case_index)
        );

        check(
            completion_time > start_time,
            "Invalid computation timestamps"
        );

        // Derive elapsed cycles directly from clock-edge timestamps.
        cycles = int'((completion_time - start_time) / CLK_PERIOD);

        total_compute_cycles += cycles;

        if (cycles < min_compute_cycles)
            min_compute_cycles = cycles;

        if (cycles > max_compute_cycles)
            max_compute_cycles = cycles;

        $display("METRICS: case=%0d compute_cycles=%0d outputs=%0d MAC_operations=36 MAC_utilization=%0.2f%%", case_index, cycles, output_count, 100.0 * 36.0 / cycles);

        check(
            case_operand_writes == 25,
            $sformatf("Case %0d: expected 25 operand writes", case_index)
        );

        loading_span_cycles =
            int'((last_write_time - first_write_time) / CLK_PERIOD);

        handoff_cycles =
            int'((start_time - last_write_time) / CLK_PERIOD);

        end_to_end_cycles =
            int'((completion_time - first_write_time) / CLK_PERIOD);

        check(
            end_to_end_cycles ==
                loading_span_cycles + handoff_cycles + cycles,
            "Timing intervals do not add up"
        );

        total_loading_span_cycles += loading_span_cycles;
        total_handoff_cycles += handoff_cycles;
        total_end_to_end_cycles += end_to_end_cycles;

        $display(
            "TIMING: case=%0d writes=%0d loading_span_cycles=%0d handoff_cycles=%0d compute_cycles=%0d end_to_end_cycles=%0d elapsed_ns=%0.2f",
            case_index,
            case_operand_writes,
            loading_span_cycles,
            handoff_cycles,
            cycles,
            end_to_end_cycles,
            real'(completion_time - first_write_time)
        );
        @(posedge clk);
        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0) && (window_index === 2'd3) && (output_data === expected[case_index*4 + 3]), $sformatf("Case %0d: final result or completion pulse incorrect", case_index));

        $display("PASS: Case %0d, four buffered outputs match Python", case_index);
    endtask

    initial begin
        n_rst = 1'b0;
        start = 1'b0;
        load_valid = 1'b0;
        load_weight = 1'b0;
        load_addr = '0;
        load_data = '0;
        matched_outputs = 0;
        total_compute_cycles = 0;
        min_compute_cycles = 32'h7fffffff;
        max_compute_cycles = 0;
        total_operand_writes = 0;
        case_operand_writes = 0;
        first_write_time = 0;
        last_write_time = 0;
        total_loading_span_cycles = 0;
        total_handoff_cycles = 0;
        total_end_to_end_cycles = 0;

        $readmemh("vectors/case_count.hex", case_count_mem);

        check(!$isunknown(case_count_mem[0]), "Missing or invalid case_count.hex");

        check((case_count_mem[0] > 0) && (case_count_mem[0] <= MAX_CASES), "Vector case count exceeds supported range");

        case_count = int'(case_count_mem[0]);

        // Read exactly the populated portion of each array.
        $readmemh("vectors/images.hex", images, 0, case_count*16 - 1);

        $readmemh("vectors/weights.hex", weights, 0, case_count*9 - 1);

        $readmemh("vectors/expected.hex", expected, 0, case_count*4 - 1);

        for (int i = 0; i < case_count*16; i++)
            check(!$isunknown(images[i]), $sformatf("Missing image vector word %0d", i));

        for (int i = 0; i < case_count*9; i++)
            check(!$isunknown(weights[i]), $sformatf("Missing weight vector word %0d", i));

        for (int i = 0; i < case_count*4; i++)
            check(!$isunknown(expected[i]), $sformatf("Missing expected vector word %0d", i));

        reset_dut;
        #10;

        check((busy === 1'b0) && (done === 1'b0) && (output_valid === 1'b0), "Controller not idle after reset");

        // No reset between cases: each run replaces stored operands.
        for (int case_index = 0; case_index < case_count; case_index++)
            run_case(case_index);

        $display("All %0d cases passed; %0d buffered outputs matched Python.", case_count, matched_outputs);

        check(
            total_operand_writes == case_count * 25,
            "Unexpected operand-loading write count"
        );

        $display("----- Buffered accelerator metrics -----");

        $display(
            "Cases=%0d outputs=%0d operand_writes=%0d",
            case_count, matched_outputs, total_operand_writes
        );

        $display(
            "Compute cycles: min=%0d max=%0d average=%0.2f",
            min_compute_cycles,
            max_compute_cycles,
            real'(total_compute_cycles) / case_count
        );

        $display(
            "Overall compute MAC utilization=%0.2f%%",
            100.0 * (case_count * 36.0) / total_compute_cycles);
        
        $display(
            "Average loading span=%0.2f cycles",
            real'(total_loading_span_cycles) / case_count
        );

        $display(
            "Average last-write-to-start interval=%0.2f cycles",
            real'(total_handoff_cycles) / case_count
        );

        $display(
            "Average first-write-to-completion=%0.2f cycles",
            real'(total_end_to_end_cycles) / case_count
        );
        
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "Buffered vector testbench timed out");
    end

endmodule

/* verilator coverage_on */