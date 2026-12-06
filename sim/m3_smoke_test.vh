`ifndef M3_SMOKE_TEST_VH
`define M3_SMOKE_TEST_VH

// The including testbench defines "integer m3_failure_count".
task m3_check_equal32;
    input [31:0] actual;
    input [31:0] expected;
    input [8*96-1:0] check_name;
    begin
        if (actual !== expected) begin
            m3_failure_count = m3_failure_count + 1;
            $display("FAIL: %0s expected=0x%08h actual=0x%08h time=%0t",
                     check_name, expected, actual, $time);
        end
    end
endtask

task m3_check_known32;
    input [31:0] value;
    input [8*96-1:0] check_name;
    begin
        // A reduction XOR is unknown if any bit is X; it is also unknown if
        // any bit is Z, which catches both unsafe simulation states.
        if ((^value) === 1'bx) begin
            m3_failure_count = m3_failure_count + 1;
            $display("FAIL: %0s contains X/Z value=0x%08h time=%0t",
                     check_name, value, $time);
        end
    end
endtask

task m3_check_true;
    input condition;
    input [8*96-1:0] check_name;
    begin
        if (condition !== 1'b1) begin
            m3_failure_count = m3_failure_count + 1;
            $display("FAIL: %0s time=%0t", check_name, $time);
        end
    end
endtask

task m3_check_known1;
    input value;
    input [8*96-1:0] check_name;
    begin
        if (value !== 1'b0 && value !== 1'b1) begin
            m3_failure_count = m3_failure_count + 1;
            $display("FAIL: %0s contains X/Z time=%0t", check_name, $time);
        end
    end
endtask

`endif

