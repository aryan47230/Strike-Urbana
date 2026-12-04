// AI-assisted. Replays the team's recorded Nunchuk captures (resampled to 200 Hz by
// models/swing_model.py) through nunchuk_swing and checks every throw / drop /
// cancel and its speed, spin, pull and quality against the Python golden model.
module swing_replay_tb;
    logic clk = 0, rst = 1, valid = 0, sample_tick = 0, z_down = 0;
    logic [9:0] ax, ay, az;
    logic throw_pulse, drop_pulse, cancel_pulse;
    logic [16:0] speed; logic signed [7:0] spin, pull; logic [1:0] quality, swing_state;
    logic [5:0] power, power_live; logic [9:0] mag_live, g_mag; logic signed [7:0] roll_live;
    always #5 clk = ~clk;

    nunchuk_swing dut (.clk, .rst, .enable(1'b1), .valid, .sample_tick, .z_down, .joy_x(8'd128),
        .accel_x(ax), .accel_y(ay), .accel_z(az), .throw_pulse, .drop_pulse, .cancel_pulse,
        .speed, .spin, .pull, .quality, .power, .swing_state, .power_live, .mag_live,
        .roll_live, .g_mag);

    logic [39:0] trace [0:99999];
    integer n_samples, idx, fd, errors = 0, matched = 0, expected = 0;
    integer e_idx [0:255]; byte e_kind [0:255]; integer e_spd [0:255], e_spin [0:255], e_pull [0:255], e_q [0:255];
    integer got = 0;
    initial begin
        string kind; integer a, b, c, d, i, r;
        for (i = 0; i < 100000; i++) trace[i] = 40'hxxxxxxxxxx;
        $readmemh("swing_trace.mem", trace);
        fd = $fopen("swing_expect.txt", "r");
        while (!$feof(fd)) begin
            r = $fscanf(fd, "%d %s", a, kind);
            if (r == 2) begin
                e_idx[expected] = a; e_kind[expected] = kind[0];
                if (kind == "T") r = $fscanf(fd, "%d %d %d %d", e_spd[expected], e_spin[expected], e_pull[expected], e_q[expected]);
                expected++;
            end
        end
        $fclose(fd);
        repeat (5) @(posedge clk);
        rst = 0;
        for (idx = 0; trace[idx] !== 40'hxxxxxxxxxx; idx++) begin
            if (trace[idx] == 40'hffffffffff) begin
                rst = 1; valid = 0; repeat (3) @(posedge clk); rst = 0;
                continue;
            end
            ax = trace[idx][37:28]; ay = trace[idx][25:16]; az = trace[idx][13:4];
            z_down = trace[idx][0];
            valid = 1;
            @(posedge clk); sample_tick = 1; @(posedge clk); sample_tick = 0;
            repeat (150) @(posedge clk);
        end
        if (got != expected) begin $display("FAIL event count rtl=%0d model=%0d", got, expected); errors++; end
        if (errors == 0) $display("PASS swing replay: %0d events (throws/drops/cancels) match the golden model bit-exactly", matched);
        else $display("FAIL swing replay: %0d mismatches", errors);
        $finish;
    end

    always @(posedge clk) if (throw_pulse || drop_pulse || cancel_pulse) begin
        byte k;
        k = throw_pulse ? "T" : drop_pulse ? "D" : "C";
        if (got >= expected || e_idx[got] != idx || e_kind[got] != k ||
            (k == "T" && (e_spd[got] != speed || e_spin[got] != spin || e_pull[got] != pull || e_q[got] != quality))) begin
            errors++;
            $display("MISMATCH #%0d sample %0d kind %s speed %0d spin %0d pull %0d q %0d | model sample %0d kind %s speed %0d spin %0d pull %0d q %0d",
                got, idx, k, speed, spin, pull, quality, e_idx[got], e_kind[got], e_spd[got], e_spin[got], e_pull[got], e_q[got]);
        end else matched++;
        got++;
    end
endmodule
