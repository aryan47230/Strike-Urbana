// AI-assisted Strike-Urbana v2 HUD overlay. Cite per course policy.
// Text layers from the 8x12 font ROM: a small 8x16 grid (scoreboard, info line) and a
// 2x 16x32 grid (menu, banners, REPLAY, GAME OVER), plus power/spin meters and a pin map.
// Output is valid four clocks after draw_x/draw_y (matches bowling_renderer).
module bowling_hud #(
    parameter ASSET_DIR = "C:/Users/aryan/ECE385Final/assets/"
) (
    input  logic clk,
    input  logic [9:0] draw_x, draw_y,
    input  logic [3:0] stage,
    input  logic [1:0] mode, cpu_level, oil_sel, menu_row,
    input  logic player, cpu_turn,
    input  logic [3:0] frame,
    input  logic [1:0] ball_no,
    input  logic [3:0] banner,
    input  logic [7:0] last_mph10,
    input  logic signed [7:0] last_spin,
    input  logic [1:0] last_quality,
    input  logic [3:0] pins_this_ball,
    input  logic [7:0] anim,
    input  logic [3:0]  marks [0:1][0:29],
    input  logic [11:0] tot_bcd [0:1][0:9],
    input  logic [9:0]  tot_ok [0:1],
    input  logic [1:0] sw_state,
    input  logic [5:0] power_live,
    input  logic signed [7:0] roll_live,
    input  logic nunchuk_valid,
    input  logic [9:0] standing,
    output logic [1:0] hud_mode,
    output logic [11:0] hud_rgb
);
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8;
    logic [7:0] glyph [0:515];
    initial $readmemh({ASSET_DIR, "glyph.mem"}, glyph);

    function automatic logic [5:0] gid(input logic [7:0] c);
        if (c >= "0" && c <= "9") return 6'(c - "0");
        if (c >= "A" && c <= "Z") return 6'(c - "A" + 8'd10);
        case (c)
            "-": return 6'd37; "!": return 6'd38; "/": return 6'd39; ".": return 6'd40;
            ":": return 6'd41; ">": return 6'd42; "+": return 6'd42;
            default: return 6'd36;
        endcase
    endfunction
    // character i (0-based) of a 20-character string
    function automatic logic [7:0] ch20(input logic [159:0] s, input logic [4:0] i);
        return i < 20 ? s[8*(19 - i) +: 8] : " ";
    endfunction
    function automatic logic [7:0] dig(input logic [3:0] d);
        return 8'("0") + {4'd0, d};
    endfunction

    // ------------------------------------------------------------ small grid
    wire [6:0] cx = 7'(draw_x >> 3);
    wire [4:0] ry = 5'(draw_y >> 4);
    wire [3:0] gy = draw_y[3:0] - 4'd2;
    wire show_sb = stage == SETUP || stage == THINK || stage == RESULT || stage == SWEEP ||
                   stage == OVER || stage == DROP;
    wire two = mode != 0;
    wire [2:0] sb_rows = two ? 3'd5 : 3'd3;

    logic [7:0] sch;              // small-grid character
    logic [11:0] scol;
    logic spanel;
    always_comb begin
        logic [6:0] k;
        logic [3:0] f, sub;
        sch = " "; scol = 12'hFFF; spanel = 0;
        // frame column decode: cols 1..6 names, frame f at cols 8+7f .. 14+7f
        k = cx - 7'd8; f = 4'd15; sub = 0;
        if (cx >= 8 && cx < 78) begin f = 4'(k / 7); sub = 4'(k % 7); end
        if (show_sb && ry < 5'(sb_rows)) begin
            spanel = 1;
            if (ry == 0) begin
                if (f < 10) begin
                    if (f == 9) sch = sub == 2 ? "1" : sub == 3 ? "0" : " ";
                    else if (sub == 3) sch = dig(f + 1'b1);
                end
                scol = 12'hAAB;
            end else begin
                logic p;
                logic total_row;
                p = ry >= 3;
                total_row = ry == 2 || ry == 4;
                if (cx >= 1 && cx < 7) begin
                    logic [47:0] nm;
                    if (!total_row) begin
                        if (mode == 3) nm = p ? "CPU 2 " : "CPU 1 ";
                        else if (mode == 2 && p) nm = cpu_level == 0 ? "CPU E " : cpu_level == 1 ? "CPU M " : "CPU H ";
                        else nm = p ? "P2    " : "P1    ";
                    end else nm = "      ";
                    sch = nm[8*(6 - (cx - 1)) - 1 -: 8];
                    scol = (p == player && stage != OVER) ? 12'hFE3 : 12'hFFF;
                end else if (f < 10) begin
                    if (!total_row) begin
                        logic [3:0] m;
                        logic [1:0] b;
                        b = f == 9 ? (sub == 1 ? 2'd0 : sub == 3 ? 2'd1 : sub == 5 ? 2'd2 : 2'd3)
                                   : (sub == 2 ? 2'd0 : sub == 4 ? 2'd1 : 2'd3);
                        m = b == 3 ? 4'd0 : marks[p][5'(3 * f + b)];
                        sch = m == 1 ? "X" : m == 2 ? "/" : m == 3 ? "-" : (m >= 4 && m <= 12) ? dig(m - 4'd3) : " ";
                        scol = m == 1 ? 12'hF64 : m == 2 ? 12'h6CF : 12'hFFF;
                    end else if (tot_ok[p][f]) begin
                        logic [11:0] t;
                        t = tot_bcd[p][f];
                        if (sub == 2) sch = t[11:8] != 0 ? dig(t[11:8]) : " ";
                        else if (sub == 3) sch = (t[11:8] != 0 || t[7:4] != 0) ? dig(t[7:4]) : " ";
                        else if (sub == 4) sch = dig(t[3:0]);
                        scol = 12'hFFF;
                    end
                end
            end
        end
        // info line (row 28)
        if (ry == 5'd28) begin
            logic [159:0] a, b;
            a = "                    "; b = "                    ";
            case (stage)
                MENU:   begin a = "   STICK UP/DN/LR SE"; b = "LECT   Z OR C START "; end
                SETUP:  if (cpu_turn) begin a = "                    "; b = "                    "; end
                        else if (!nunchuk_valid) begin a = "NO NUNCHUK  BTN1 STR"; b = "AIGHT  BTN2 HOOK    "; end
                        else if (sw_state != 0) begin a = "   SWING AND LET GO "; b = "OF Z TO RELEASE     "; end
                        else begin a = "STICK MOVE  C+STICK "; b = "AIM  HOLD Z + SWING "; end
                THINK:  begin a = "     CPU IS THINKING"; b = "...                 "; end
                ROLL, RESULT: begin
                    a = {"SPEED ", dig(4'(last_mph10 / 100)), dig(4'((last_mph10 / 10) % 10)), ".",
                         dig(4'(last_mph10 % 10)), " MPH SPIN "};
                    b = {last_spin < 0 ? "-" : "+", dig(4'(((last_spin < 0 ? -last_spin : last_spin) / 100))),
                         dig(4'((((last_spin < 0 ? -last_spin : last_spin)) / 10) % 10)),
                         dig(4'(((last_spin < 0 ? -last_spin : last_spin)) % 10)),
                         last_quality == 1 ? "  EARLY RELEASE " : last_quality == 2 ? "  LATE RELEASE  " : "                "};
                end
                REPLAY: begin a = "      STRIKE REPLAY "; b = " Z TO SKIP          "; end
                OVER:   begin a = "     GAME OVER   Z O"; b = "R C FOR MENU        "; end
                DROP:   begin a = "   YOU DROPPED THE B"; b = "ALL  TRY AGAIN      "; end
                default: ;
            endcase
            spanel = 1;
            sch = cx < 40 ? (cx < 20 ? ch20(a, 5'(cx)) : ch20(b, 5'(cx - 20))) : " ";
            scol = 12'hFFF;
            if (cx >= 40) sch = " ";
            if (cx >= 60 && (stage == SETUP || stage == ROLL || stage == RESULT || stage == THINK)) begin
                logic [159:0] fr;
                fr = {"FRAME ", frame == 10 ? "10" : {" ", dig(frame)}, " BALL ", dig({2'd0, ball_no}), "     "};
                sch = ch20(fr, 5'(cx - 60));
                scol = 12'hFE3;
            end
        end
    end

    // ------------------------------------------------------------ big grid (2x)
    wire [5:0] bx = 6'(draw_x >> 4);
    wire [3:0] by = 4'(draw_y >> 5);
    wire [3:0] bgy = 4'(draw_y[4:1]) - 4'd2;
    logic [7:0] bch;
    logic [11:0] bcol;
    logic bpanel;
    always_comb begin
        logic [159:0] line;
        logic [5:0] c0;
        line = "                    "; c0 = 10; bch = " "; bcol = 12'hFFF; bpanel = 0;
        if (stage == MENU) begin
            bpanel = by >= 1 && by <= 11;
            case (by)
                4'd2: begin line = "   STRIKE  URBANA   "; bcol = 12'hFC3; end
                4'd5: line = {menu_row == 0 ? ">" : " ", "MODE  ", mode == 0 ? "PRACTICE     " : mode == 1 ? "2 PLAYERS    " :
                              mode == 2 ? "VS CPU       " : "CPU DEMO     "};
                4'd7: line = {menu_row == 1 ? ">" : " ", "CPU   ", cpu_level == 0 ? "EASY         " :
                              cpu_level == 1 ? "MEDIUM       " : "HARD         "};
                4'd9: line = {menu_row == 2 ? ">" : " ", "OIL   ", oil_sel == 0 ? "HOUSE        " :
                              oil_sel == 1 ? "LONG HOOK    " : "SPORT        "};
                default: ;
            endcase
            if (by == 4'd5 + {menu_row, 1'b0} && by != 4'd2) bcol = 12'h6FF;
        end else if ((stage == RESULT || stage == DROP) && by == 4'd6 && anim > 8'd2) begin
            case (banner)
                4'd1: begin line = "      STRIKE!       "; bcol = 12'hFD2; end
                4'd2: begin line = "      SPARE!        "; bcol = 12'h6DF; end
                4'd3: begin line = "      GUTTER        "; bcol = 12'hAAA; end
                4'd4: begin line = {"      ", dig(pins_this_ball), pins_this_ball == 1 ? " PIN        " : " PINS       ", " "}; bcol = 12'hFFF; end
                4'd5: begin line = "     DROPPED!       "; bcol = 12'hF84; end
                4'd6: begin line = "      TURKEY!       "; bcol = 12'hF6F; end
                4'd7: begin line = "      SPLIT!        "; bcol = 12'hF85; end
                4'd8: begin line = "      DOUBLE!       "; bcol = 12'hFD2; end
                4'd9: begin line = "       MISS         "; bcol = 12'hAAA; end
                default: ;
            endcase
        end else if (stage == REPLAY && by == 4'd1 && anim[5]) begin
            line = "REPLAY              "; c0 = 1; bcol = 12'hF33;
        end else if (stage == OVER && by == 4'd6) begin
            line = "     GAME  OVER     "; bcol = 12'hFD2;
        end
        if (bx >= c0 && bx < c0 + 20) bch = ch20(line, 5'(bx - c0));
    end

    // ------------------------------------------------------------ meters and pin map
    logic [1:0] mmode;
    logic [11:0] mcol;
    always_comb begin
        mmode = 0; mcol = 0;
        if (stage == SETUP && !cpu_turn && sw_state != 0) begin
            // power: vertical bar at the right
            if (draw_x >= 600 && draw_x < 616 && draw_y >= 176 && draw_y < 436) begin
                logic [9:0] h;
                h = 10'd435 - draw_y;
                mmode = 2;
                if (draw_x > 601 && draw_x < 614 && draw_y > 177 && h < {2'd0, power_live, 2'd0}) begin
                    mmode = 1; mcol = h > 10'd200 ? 12'hF33 : h > 10'd130 ? 12'hFD2 : 12'h3E5;
                end
            end
            // spin: horizontal bar from the centre
            if (draw_y >= 420 && draw_y < 428 && draw_x >= 256 && draw_x < 384) begin
                logic signed [10:0] o, rl;
                o = $signed({1'b0, draw_x}) - 11'sd320;
                rl = 11'(roll_live >>> 1);
                mmode = 2;
                if (draw_x == 320) begin mmode = 1; mcol = 12'hFFF; end
                else if ((rl > 0 && o > 0 && o <= rl) || (rl < 0 && o < 0 && o >= rl)) begin mmode = 1; mcol = 12'h6CF; end
            end
        end
        if (stage == ROLL || stage == RESULT || stage == REPLAY || stage == SETUP) begin
            // pin map (top right): head pin nearest the bottom
            for (int i = 0; i < 10; i++) begin
                logic [9:0] px, py;
                case (i)
                    0: begin px = 594; py = 64; end
                    1: begin px = 586; py = 52; end
                    2: begin px = 602; py = 52; end
                    3: begin px = 578; py = 40; end
                    4: begin px = 594; py = 40; end
                    5: begin px = 610; py = 40; end
                    6: begin px = 570; py = 28; end
                    7: begin px = 586; py = 28; end
                    8: begin px = 602; py = 28; end
                    default: begin px = 618; py = 28; end
                endcase
                if (stage != SETUP || !(draw_y < 96))
                    ;
                if (draw_x >= px - 4 && draw_x < px + 4 && draw_y >= py - 4 && draw_y < py + 4 &&
                    (stage == ROLL || stage == REPLAY)) begin
                    mmode = 1; mcol = standing[i] ? 12'hFFF : 12'h533;
                end
            end
        end
    end

    // ------------------------------------------------------------ pipeline
    logic [5:0] a_sg, a_bg;
    logic [3:0] a_sy, a_by;
    logic [2:0] a_sx, a_bx;
    logic a_sv, a_bv, a_sp, a_bp, a_line;
    logic [11:0] a_scol, a_bcol, a_mcol;
    logic [1:0] a_mmode;
    always_ff @(posedge clk) begin                        // stage A (valid n+1)
        a_sg <= gid(sch); a_sy <= gy; a_sx <= draw_x[2:0]; a_sv <= gy < 12 && sch != " ";
        a_bg <= gid(bch); a_by <= bgy; a_bx <= draw_x[3:1]; a_bv <= bgy < 12 && bch != " " && draw_y[4:1] >= 2;
        a_sp <= spanel; a_bp <= bpanel; a_scol <= scol; a_bcol <= bcol;
        a_mmode <= mmode; a_mcol <= mcol;
        a_line <= show_sb && ry < 5'(sb_rows) && ((draw_x >= 64 && draw_x < 624 && (draw_x - 10'd64) % 56 == 0) ||
                  (draw_y[3:0] == 0 && ry != 0 && (ry == 1 || ry == 3)));
    end
    logic b_s, b_b;
    logic [1:0] b_mode;
    logic [11:0] b_rgb;
    always_ff @(posedge clk) begin                        // stage B (valid n+2)
        logic sbit, bbit;
        sbit = a_sv && glyph[10'(a_sg) * 10'd12 + 10'(a_sy)][3'd7 - a_sx];
        bbit = a_bv && glyph[10'(a_bg) * 10'd12 + 10'(a_by)][3'd7 - a_bx];
        b_mode <= 0; b_rgb <= 0;
        if (a_sp || a_bp) b_mode <= 2;
        if (a_line) begin b_mode <= 1; b_rgb <= 12'h779; end
        if (a_mmode != 0) begin b_mode <= a_mmode; b_rgb <= a_mcol; end
        if (sbit) begin b_mode <= 1; b_rgb <= a_scol; end
        if (bbit) begin b_mode <= 1; b_rgb <= a_bcol; end
    end
    logic [1:0] c_mode;
    logic [11:0] c_rgb;
    always_ff @(posedge clk) begin                        // delay to n+4
        c_mode <= b_mode; c_rgb <= b_rgb;
        hud_mode <= c_mode; hud_rgb <= c_rgb;
    end
endmodule
