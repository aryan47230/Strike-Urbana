// AI-assisted. Chaos level balance probe (rev12): for each level, sweep start x, aim and spin
// with the physics engine alone, once with the level's power-up pickup and once without it,
// and report how many throws reach the per-shot target (goal / shots, or clearing a split).
// The jump is pressed automatically 5 ft before a low wall. Used to tune bowling_pkg.
module chaos_probe_tb;
    import bowling_pkg::*;
    logic clk = 0, rst = 1, start = 0, step = 0;
    always #5 clk = ~clk;
    logic signed [31:0] x0;
    logic signed [6:0] angle;
    logic [16:0] speed;
    logic signed [7:0] spin;
    logic [9:0] standing_in;
    chaos_lvl_t lv;
    logic [2:0] pk;
    logic jump;
    logic pad_try = 1;
    logic busy, done, ball_active, gutter, entry_valid, ev_ball_hit, ev_pin_fall, ev_wall;
    logic signed [31:0] ball_x, ball_y, entry_x, pin_x [0:9], pin_y [0:9], ball2_x, ball2_y, wall_x [0:1];
    logic signed [15:0] spin_q, pin_ux [0:9], pin_uy [0:9];
    logic [2:0] pin_state [0:9];
    logic [11:0] pin_tilt [0:9];
    logic [9:0] standing_mask;
    logic signed [23:0] ball_z;
    logic ball2_active, picked, blocked, jumped;
    bowling_physics dut (.clk, .rst, .start, .step, .x0, .angle, .speed, .spin_in(spin), .seed(16'h1234),
        .standing_in, .oil_end(32'(OIL_END_HOUSE)), .tick(1'b0), .replay(1'b0), .jump, .iron(lv.iron), .narrow(lv.narrow),
        .hz_ta(lv.ta), .hz_tb(lv.tb), .hz_a0(lv.a0), .hz_a1(lv.a1), .hz_b0(lv.b0), .hz_b1(lv.b1), .wind(lv.wind),
        .wall0(lv.w0), .wall1(lv.w1), .ramp_y(lv.ry), .ramp_x(lv.rx), .pk, .pk_y(lv.py), .pk_x(lv.px),
        .busy, .done, .ball_z, .ball2_x, .ball2_y, .ball2_active, .wall_x, .picked, .blocked, .jumped,
        .ball_x, .ball_y, .ball_active, .gutter, .spin_q, .pin_x, .pin_y, .pin_state, .pin_tilt, .pin_ux, .pin_uy,
        .standing_mask, .entry_x, .entry_valid, .ev_ball_hit, .ev_pin_fall, .ev_wall);

    localparam int XS [7] = '{-12, -8, -4, 0, 4, 8, 12};
    localparam int AS [7] = '{-40, -24, -12, 0, 12, 24, 40};
    localparam int SS [13] = '{-127, -90, -60, -40, -25, -12, 0, 12, 25, 40, 60, 90, 127};
    task automatic throw_one(output int pins, output logic was_picked, output logic was_blocked);
        @(posedge clk); start <= 1; @(posedge clk); start <= 0;
        @(posedge clk); @(posedge clk);                  // let busy / done update before testing them
        while (busy) @(posedge clk);
        while (!done) begin
            // rev16: on a launch-pad level press jump while the ball is on the pad (pad_try = 1)
            jump <= lv.jump && lv.w0.y != 0 && (lv.ta == 3'(HZ_PAD) ?
                    (pad_try ? (ball_y[31:26] == 0 && ball_y[25:20] >= lv.a0 && ball_y[25:20] < lv.a1) :
                               (ball_y > (32'(lv.w0.y) <<< 20) - 32'sd4718592)) :
                    (!lv.w0.tall && ball_y > (32'(lv.w0.y) <<< 20) - 32'sd4718592 && ball_y < (32'(lv.w0.y) <<< 20)));
            @(posedge clk); step <= 1; @(posedge clk); step <= 0;
            @(posedge clk); while (busy) @(posedge clk);
        end
        jump <= 0;
        pins = 0;
        for (int i = 0; i < 10; i++) if (standing_in[i] && !standing_mask[i]) pins++;
        was_picked = picked; was_blocked = blocked;
    endtask

    initial begin
        int pins, best, ok, nblk, npk, need, shotsn, only, wy, whw, l0, l1, fine, ntot, tx, ta, ts;
        logic pkd, blk;
        speed = 17'(17 * MPH_Q16); jump = 0;
        repeat (4) @(posedge clk); rst = 0;
        // optional probe_cfg.txt "level wy whw fine x aim spin" (fine 1 = 13 spins instead of 5,
        // fine 2 = one throw with the given x (in), aim and spin): run one level (1-based), overriding its first
        // wall when wy / whw are not 0 (plusargs do not survive the Windows xsim launcher)
        l0 = 0; l1 = N_LEVELS; wy = 0; whw = 0; fine = 0;
        begin
            integer fd;
            fd = $fopen("probe_cfg.txt", "r");
            if (fd != 0) begin
                void'($fscanf(fd, "%d %d %d %d %d %d %d", only, wy, whw, fine, tx, ta, ts)); $fclose(fd);
                l0 = only - 1; l1 = only;
            end
        end
        for (int l = l0; l < l1; l++) begin
            lv = chaos_level(4'(l));
            if (wy != 0) lv.w0.y = 6'(wy);
            if (whw != 0) lv.w0.hw = 5'(whw);
            for (int with_pk = 1; with_pk >= 0; with_pk--) begin
                if (with_pk == 0 && lv.pk == 0 && lv.ta != 3'(HZ_PAD)) continue;
                pad_try = with_pk;   // pad level: second pass jumps 5 ft before the wall instead
                pk = with_pk ? lv.pk : 3'd0;
                ok = 0; best = 0; nblk = 0; npk = 0; ntot = 0;
                for (int r = 0; r < (lv.kind ? 4 : 1); r++) begin
                    int ok_r;
                    ok_r = ok;
                    standing_in = lv.kind ? chaos_split(lv.rack, 2'(r)) : 10'h3FF;
                    need = lv.kind ? $countones(standing_in) : (lv.goal + lv.shots - 1) / lv.shots;
                    if (fine == 3) begin                     // rev20: fine straight sweep, x -16..16 in, aim -40..40 (step 2)
                        for (int xi = -16; xi <= 16; xi += 2) for (int ai = -40; ai <= 40; ai += 2) begin
                            x0 = 32'(xi) <<< 16; angle = 7'(ai); spin = 8'(ts); ntot++;
                            throw_one(pins, pkd, blk);
                            if (pins >= need) begin
                                ok++;
                                if (ok <= 12) $display("    clear: x %0d aim %0d -> %0d pins (picked %0d)", xi, ai, pins, pkd);
                            end
                            if (pins > best) best = pins;
                            if (blk) nblk++;
                            if (pkd) npk++;
                        end
                    end else
                    for (int a = 0; a < 7; a++) for (int b = 0; b < 7; b++) for (int c = 0; c < 13; c++) begin
                        if (!fine && c != 0 && c != 2 && c != 6 && c != 10 && c != 12) continue;   // coarse: +-127, +-60, 0
                        x0 = 32'(XS[a]) <<< 16; angle = 7'(AS[b]); spin = 8'(SS[c]); ntot++;
                        if (fine == 2) begin                 // one throw: x (in), aim, spin from the cfg
                            if (a != 0 || b != 0 || c != 0) continue;
                            x0 = 32'(tx) <<< 16; angle = 7'(ta); spin = 8'(ts);
                        end
                        throw_one(pins, pkd, blk);
                        if (fine == 2) $display("  throw x %0d aim %0d spin %0d: %0d pins, picked %0d, blocked %0d, entry x %0d in",
                                                tx, ta, ts, pins, pkd, blk, entry_x >>> 16);
                        if (pins >= need) ok++;
                        if (pins > best) best = pins;
                        if (blk) nblk++;
                        if (pkd) npk++;
                    end
                    if (lv.kind) $display("    rack %b: %0d throws clear it", standing_in, ok - ok_r);
                end
                $display("level %0d %s: %0d of %0d throws reach the target (%0d pins), best %0d, blocked %0d, picked %0d",
                         l + 1, with_pk ? "with pickup   " : "WITHOUT pickup", ok, ntot,
                         lv.kind ? 2 : (lv.goal + lv.shots - 1) / lv.shots, best, nblk, npk);
            end
        end
        $finish;
    end
endmodule
