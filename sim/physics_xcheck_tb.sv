// AI-assisted. Spec 5.5 / 11: bowling_physics must match models/physics_model.py
// bit-exactly. Each vector is a random throw (some second balls, three oil patterns)
// with the golden model's final standing mask, substep count, and every body position.
module physics_xcheck_tb;
    import bowling_pkg::*;
    logic clk = 0, rst = 1, start = 0, step = 0;
    logic signed [31:0] x0, oil_end;
    logic signed [6:0] angle; logic [16:0] speed; logic signed [7:0] spin; logic [15:0] seed;
    logic [9:0] standing_in;
    logic busy, done, ball_active, gutter, entry_valid, ev_ball_hit, ev_pin_fall, ev_wall;
    logic signed [31:0] ball_x, ball_y, entry_x;
    logic signed [15:0] spin_q;
    logic signed [31:0] pin_x [0:9], pin_y [0:9];
    logic [2:0] pin_state [0:9]; logic [11:0] pin_tilt [0:9];
    logic signed [15:0] pin_ux [0:9], pin_uy [0:9];
    logic [9:0] standing_mask;
    always #5 clk = ~clk;

    bowling_physics dut (.clk, .rst, .start, .step, .x0, .angle, .speed, .spin_in(spin), .seed,
        .standing_in, .oil_end, .tick(1'b0), .replay(1'b0), .jump(1'b0), .iron(1'b0), .narrow(1'b0),
        .hz_ta(3'd0), .hz_tb(3'd0), .hz_a0(6'd0), .hz_a1(6'd0), .hz_b0(6'd0), .hz_b1(6'd0), .wind(3'sd0),
        .wall0('0), .wall1('0), .ramp_y(6'd0), .ramp_x(6'sd0), .pk(3'd0), .pk_y(6'd0), .pk_x(6'sd0),
        .ball_z(), .ball2_x(), .ball2_y(), .ball2_active(), .wall_x(), .picked(), .blocked(), .jumped(), .busy, .done, .ball_x, .ball_y, .ball_active, .gutter, .spin_q,
        .pin_x, .pin_y, .pin_state, .pin_tilt, .pin_ux, .pin_uy, .standing_mask, .entry_x,
        .entry_valid, .ev_ball_hit, .ev_pin_fall, .ev_wall);

    integer fd, r, n = 0, errors = 0, steps_rtl, max_cycles = 0, cyc;
    longint unsigned f [0:40];
    initial begin
        fd = $fopen("physics_vectors.txt", "r");
        repeat (4) @(posedge clk); rst = 0;
        while (!$feof(fd)) begin
            r = 0;
            for (int i = 0; i < 41; i++) r += $fscanf(fd, "%d", f[i]);
            if (r != 41) break;
            x0 = f[0]; angle = f[1]; speed = f[2]; spin = f[3]; seed = f[4]; standing_in = f[5]; oil_end = f[6];
            @(posedge clk); start = 1; @(posedge clk); start = 0;
            steps_rtl = 0;
            while (!done || busy) begin
                @(posedge clk);
                if (!busy && !done) begin
                    step = 1; @(posedge clk); step = 0; cyc = 0;
                    while (!busy) @(posedge clk);
                    while (busy) begin @(posedge clk); cyc++; end
                    if (cyc > max_cycles) max_cycles = cyc;
                    steps_rtl++;
                end
            end
            begin
                bit bad;
                bad = standing_mask != f[7] || steps_rtl != f[8] || ball_x != 32'(f[9]) || ball_y != 32'(f[10]);
                for (int i = 0; i < 10; i++)
                    if (pin_x[i] != 32'(f[11+3*i]) || pin_y[i] != 32'(f[12+3*i]) || pin_state[i] != f[13+3*i]) bad = 1;
                if (bad) begin
                    errors++;
                    $display("MISMATCH throw %0d: mask rtl %b model %b, steps rtl %0d model %0d, ball rtl (%0d,%0d) model (%0d,%0d)",
                             n, standing_mask, f[7][9:0], steps_rtl, f[8], ball_x, ball_y, $signed(32'(f[9])), $signed(32'(f[10])));
                    for (int i = 0; i < 10; i++)
                        if (pin_x[i] != 32'(f[11+3*i]) || pin_y[i] != 32'(f[12+3*i]) || pin_state[i] != f[13+3*i])
                            $display("   pin %0d rtl (%0d,%0d,s%0d) model (%0d,%0d,s%0d)", i+1, pin_x[i], pin_y[i], pin_state[i],
                                     $signed(32'(f[11+3*i])), $signed(32'(f[12+3*i])), f[13+3*i]);
                    if (errors > 3) begin $display("FAIL physics cross-check (stopping)"); $finish; end
                end
            end
            n++;
        end
        if (errors == 0 && n > 0)
            $display("PASS physics cross-check: %0d throws bit-exact vs golden model; worst substep %0d clocks", n, max_cycles);
        else $display("FAIL physics cross-check: %0d of %0d throws differ", errors, n);
        $finish;
    end
endmodule
