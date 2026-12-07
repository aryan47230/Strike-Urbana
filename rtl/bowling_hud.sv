// AI-assisted Strike-Urbana v2 HUD overlay. Cite per course policy.
// Text layers from the 8x12 font ROM: a small 8x16 grid (scoreboard, chaos panel, info line),
// a 2x 16x32 grid (card names, options, level cards) and a 4x title / banner layer, plus
// power/spin meters, a pin map, 16x16 icons (hearts, power-ups, stars) and the mode cards.
// rev11: fixed sentences come from a text ROM in block RAM (assets/hud_text.mem, built by
// assets/make_hud_assets.py) instead of LUT string multiplexers; only numbers are generated.
// Mode cards show a 96x72 screenshot of each mode (assets/hud_thumb.mem, 16 colours each,
// built from simulated frames by assets/make_mode_cards.py).
// Output is valid four clocks after draw_x/draw_y (matches bowling_renderer).
module bowling_hud #(
    parameter ASSET_DIR = "C:/Users/aryan/ECE385Final/assets/"
) (
    input  logic clk,
    input  logic [9:0] draw_x, draw_y,
    input  logic [3:0] stage,
    input  logic [1:0] mode, cpu_level, menu_row,
    input  logic card_dir,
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
    // chaos
    input  logic chaos,
    input  logic [2:0] clevel, chaos_start,
    input  logic [1:0] lives,
    input  logic [3:0] cshot,
    input  logic [6:0] cprog, last_pts,
    input  logic [2:0] pu,
    input  logic [6:0] spin_t,
    input  logic lend_ok, chaos_win,
    input  logic [1:0] stars,
    input  logic [1:0] goal_kind,
    input  logic [6:0] goal,
    input  logic [3:0] shots,
    input  logic signed [2:0] wind,
    output logic [1:0] hud_mode,
    output logic [11:0] hud_rgb
);
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8, LINTRO = 9, LEND = 10;
    // text ROM line numbers (assets/make_hud_assets.py)
    localparam logic [5:0] T_MENU = 1, T_NONUN = 2, T_SWING = 3, T_AIM = 4, T_THINK = 5, T_REPLAY = 6,
                           T_OVER = 7, T_DROP = 8, T_LSTART = 9, T_LCONT = 10, T_SPIN = 11, T_LNAME = 12,
                           T_HINT = 20, T_PU = 28, T_GOAL = 36, T_MODE = 40, T_MDESC = 44, T_CPU = 48,
                           T_START = 51, T_TEN = 52, T_LNAMEC = 54;

    logic [7:0] glyph [0:539];
    initial $readmemh({ASSET_DIR, "glyph.mem"}, glyph);
    (* rom_style = "block" *) logic [5:0] TXT [0:4095];
    initial $readmemh({ASSET_DIR, "hud_text.mem"}, TXT);
    (* rom_style = "block" *) logic [3:0] ICON [0:4095];
    initial $readmemh({ASSET_DIR, "hud_icons.mem"}, ICON);
    (* rom_style = "block" *) logic [3:0] THUMB [0:27647];
    initial $readmemh({ASSET_DIR, "hud_thumb.mem"}, THUMB);
    logic [11:0] TPAL [0:63];
    initial $readmemh({ASSET_DIR, "hud_thumb_pal.mem"}, TPAL);

    function automatic logic [5:0] gid(input logic [7:0] c);
        if (c >= "0" && c <= "9") return 6'(c - "0");
        if (c >= "A" && c <= "Z") return 6'(c - "A" + 8'd10);
        case (c)
            "-": return 6'd37; "!": return 6'd38; "/": return 6'd39; ".": return 6'd40;
            ":": return 6'd41; ">": return 6'd42; "<": return 6'd43; "+": return 6'd44;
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
    function automatic logic [11:0] bcd7(input logic [6:0] v);       // hundreds, tens, ones
        logic [3:0] h, t; logic [6:0] r;
        h = v >= 100 ? 4'd1 : 4'd0;
        r = v >= 100 ? v - 7'd100 : v;
        t = r >= 90 ? 9 : r >= 80 ? 8 : r >= 70 ? 7 : r >= 60 ? 6 : r >= 50 ? 5 :
            r >= 40 ? 4 : r >= 30 ? 3 : r >= 20 ? 2 : r >= 10 ? 1 : 0;
        return {h, t, 4'(r - 7'(t) * 7'd10)};
    endfunction
    // goal sentence digits (T_GOAL + kind): returns {dynamic, character}
    function automatic logic [8:0] goal_ch(input logic [5:0] col);
        logic [11:0] g;
        g = bcd7(goal);
        case (goal_kind)
            2'd0: case (col)
                      6'd7: return {1'b1, g[7:4] != 0 ? dig(g[7:4]) : " "};
                      6'd8: return {1'b1, dig(g[3:0])};
                      6'd13: return {1'b1, dig(shots)};
                      default: return 9'd0;
                  endcase
            2'd1: return col == 6'd7 ? {1'b1, dig(g[3:0])} : col == 6'd12 ? {1'b1, dig(shots)} : 9'd0;
            2'd2: return col == 6'd13 ? {1'b1, dig(g[3:0])} : col == 6'd18 ? {1'b1, dig(shots)} : 9'd0;
            default: return col == 6'd1 ? {1'b1, dig(g[3:0])} : 9'd0;
        endcase
    endfunction

    // power-up shown by the spinner: cycles fast, slows, then lands on the real one
    logic [2:0] shown_pu, cyc;
    always_comb begin
        logic [2:0] c;
        c = spin_t < 7'd24 ? spin_t[3:1] : spin_t[4:2];
        cyc = c == 3'd7 ? 3'd1 : c + 3'd1;
        shown_pu = spin_t < 7'd40 && stage == SETUP ? cyc : pu;
    end
    wire spinner = chaos && stage == SETUP && spin_t < 7'd64;
    wire cpanel = chaos && stage != MENU;

    // ------------------------------------------------------------ small grid
    wire [6:0] cx = 7'(draw_x >> 3);
    wire [4:0] ry = 5'(draw_y >> 4);
    wire [3:0] gy = draw_y[3:0] - 4'd2;
    wire show_sb = !chaos && (stage == SETUP || stage == THINK || stage == RESULT || stage == SWEEP ||
                   stage == OVER || stage == DROP);
    wire two = mode == 2'd1 || mode == 2'd2;
    wire [2:0] sb_rows = two ? 3'd5 : 3'd3;

    logic [7:0] sch;              // small-grid character (when not from the ROM)
    logic [11:0] scol, stint;     // stint != 0: opaque card fill instead of the dark panel
    logic spanel, s_rom;
    logic [5:0] s_line, s_col;
    always_comb begin
        logic [6:0] k;
        logic [3:0] f, sub;
        sch = " "; scol = 12'hFFF; spanel = 0; stint = 0; s_rom = 0; s_line = 0; s_col = 0;
        // frame column decode: cols 1..6 names, frame f at cols 8+7f .. 14+7f
        k = cx - 7'd8; f = 4'd15; sub = 0;
        if (cx >= 8 && cx < 78) begin f = 4'(k / 7); sub = 4'(k % 7); end
        if (show_sb && ry < 5'(sb_rows)) begin
            spanel = 1;
            // score card: navy header, name tabs (gold = bowler up), white frame boxes,
            // pale yellow box for the frame being bowled
            if (ry == 0) stint = cx < 78 ? 12'h235 : 12'h000;
            else if (cx < 8) stint = ((ry >= 3) == player && stage != OVER) ? 12'hFC3 : 12'h346;
            else if (cx < 78) begin
                stint = (ry == 2 || ry == 4) ? 12'hDDE : 12'hFFF;
                if ((ry >= 3) == player && stage != OVER && f == frame - 1'b1) stint = 12'hFFA;
            end
            if (ry == 0) begin
                if (f < 10) begin
                    if (f == 9) sch = sub == 2 ? "1" : sub == 3 ? "0" : " ";
                    else if (sub == 3) sch = dig(f + 1'b1);
                end
                scol = 12'hDDE;
            end else begin
                logic p;
                logic total_row;
                p = ry >= 3;
                total_row = ry == 2 || ry == 4;
                if (cx >= 1 && cx < 7) begin
                    logic [47:0] nm;
                    if (!total_row) begin
                        if (mode == 2 && p) nm = cpu_level == 0 ? "CPU E " : cpu_level == 1 ? "CPU M " : "CPU H ";
                        else nm = p ? "P2    " : "P1    ";
                    end else nm = "      ";
                    sch = nm[8*(6 - (cx - 1)) - 1 -: 8];
                    scol = (p == player && stage != OVER) ? 12'h221 : 12'hFFF;
                end else if (f < 10) begin
                    if (!total_row) begin
                        logic [3:0] m;
                        logic [1:0] b;
                        b = f == 9 ? (sub == 1 ? 2'd0 : sub == 3 ? 2'd1 : sub == 5 ? 2'd2 : 2'd3)
                                   : (sub == 2 ? 2'd0 : sub == 4 ? 2'd1 : 2'd3);
                        m = b == 3 ? 4'd0 : marks[p][5'(3 * f + b)];
                        sch = m == 1 ? "X" : m == 2 ? "/" : m == 3 ? "-" : (m >= 4 && m <= 12) ? dig(m - 4'd3) : " ";
                        scol = m == 1 ? 12'hD21 : m == 2 ? 12'h26C : m == 3 ? 12'h889 : 12'h223;
                    end else if (tot_ok[p][f]) begin
                        logic [11:0] t;
                        t = tot_bcd[p][f];
                        if (sub == 2) sch = t[11:8] != 0 ? dig(t[11:8]) : " ";
                        else if (sub == 3) sch = (t[11:8] != 0 || t[7:4] != 0) ? dig(t[7:4]) : " ";
                        else if (sub == 4) sch = dig(t[3:0]);
                        scol = 12'h112;
                    end
                end
            end
        end
        // ---------------- chaos panel: level, goal, progress, shots, power-up, wind
        if (cpanel && ry < 5'd3) begin
            spanel = 1;
            if (ry == 0) begin
                stint = 12'h235;
                if (cx >= 1 && cx < 8) begin
                    logic [55:0] lt;
                    lt = {"LEVEL ", dig({1'b0, clevel} + 4'd1)};
                    sch = lt[8*(7 - (cx - 1)) - 1 -: 8]; scol = 12'hFC3;
                end else if (cx >= 9 && cx < 29) begin
                    s_rom = 1; s_line = T_LNAME + 6'(clevel); s_col = 6'(cx - 7'd9); scol = 12'hFFF;
                end
            end else if (ry == 1) begin
                if (cx >= 1 && cx < 21) begin
                    logic [8:0] gc;
                    gc = goal_ch(6'(cx - 7'd1));
                    if (gc[8]) sch = gc[7:0];
                    else begin s_rom = 1; s_line = T_GOAL + 6'(goal_kind); s_col = 6'(cx - 7'd1); end
                    scol = 12'hBCE;
                end else if (cx >= 24 && cx < 36) begin
                    logic [95:0] pt;
                    logic [11:0] b, l;
                    b = bcd7(cprog); l = bcd7(last_pts);
                    pt = {goal_kind == 2'd0 ? "NOW " : goal_kind == 2'd3 ? "RUN " : "GOT ",
                          b[11:8] != 0 ? dig(b[11:8]) : " ", (b[11:4] != 0) ? dig(b[7:4]) : " ", dig(b[3:0]),
                          " ",
                          (stage == RESULT && goal_kind == 2'd0) ? {"+", l[7:4] != 0 ? dig(l[7:4]) : " ", dig(l[3:0])} : "   ",
                          " "};
                    sch = pt[8*(12 - (cx - 24)) - 1 -: 8];
                    scol = cx >= 32 ? 12'hFD3 : 12'hFFF;
                end else if (cx >= 40 && cx < 53) begin
                    logic [103:0] sl;
                    sl = {"SHOTS LEFT ", dig(cshot >= shots ? 4'd0 : shots - cshot), " "};
                    sch = sl[8*(13 - (cx - 40)) - 1 -: 8];
                    scol = 12'hFFF;
                end
            end else begin
                if (cx >= 3 && cx < 16) begin
                    s_rom = 1; s_line = T_PU + 6'(shown_pu); s_col = 6'(cx - 7'd3);
                    scol = shown_pu == 0 ? 12'h99A : spinner && spin_t >= 7'd40 && spin_t[2] ? 12'hFFF : 12'hFD3;
                end else if (wind != 0 && cx >= 40 && cx < 48) begin
                    logic [63:0] wl;
                    logic [1:0] w;
                    w = wind < 0 ? 2'(-wind) : 2'(wind);
                    wl = {"WIND ", w >= 1 ? (wind < 0 ? "<" : ">") : " ", w >= 2 ? (wind < 0 ? "<" : ">") : " ",
                          w >= 3 ? (wind < 0 ? "<" : ">") : " "};
                    sch = wl[8*(8 - (cx - 40)) - 1 -: 8]; scol = 12'h8EF;
                end
            end
        end
        // level card hint (row 20) and mode card description (row 23)
        if (ry == 5'd20 && stage == LINTRO && cx >= 20 && cx < 60) begin
            s_rom = 1; s_line = T_HINT + 6'(clevel); s_col = 6'(cx - 7'd20); scol = 12'hBCE;
        end
        if (ry == 5'd23 && stage == MENU && cx >= 20 && cx < 60) begin
            s_rom = 1; s_line = T_MDESC + 6'(mode); s_col = 6'(cx - 7'd20); scol = 12'hBCE;
        end
        // info line (row 28)
        if (ry == 5'd28) begin
            logic [5:0] il;
            spanel = 1;
            scol = 12'hFFF;
            il = 0;
            case (stage)
                MENU:   il = T_MENU;
                SETUP:  il = cpu_turn ? 6'd0 : spinner && spin_t < 7'd48 ? T_SPIN : !nunchuk_valid ? T_NONUN :
                             sw_state != 0 ? T_SWING : T_AIM;
                THINK:  il = T_THINK;
                REPLAY: il = T_REPLAY;
                OVER:   il = T_OVER;
                DROP:   il = T_DROP;
                LINTRO: il = T_LSTART;
                LEND:   il = T_LCONT;
                default: il = 0;
            endcase
            // the centred prompts (level cards, spinner) use the middle 40 columns
            if (il == T_LSTART || il == T_LCONT || il == T_SPIN) begin
                if (cx >= 20 && cx < 60) begin s_rom = 1; s_line = il; s_col = 6'(cx - 7'd20); end
            end else if (cx < 40) begin s_rom = 1; s_line = il; s_col = 6'(cx); end
            if (stage == ROLL || stage == RESULT) begin
                logic [159:0] a, b;
                a = {"SPEED ", dig(4'(last_mph10 / 100)), dig(4'((last_mph10 / 10) % 10)), ".",
                     dig(4'(last_mph10 % 10)), " MPH SPIN "};
                b = {last_spin < 0 ? "-" : "+", dig(4'(((last_spin < 0 ? -last_spin : last_spin) / 100))),
                     dig(4'((((last_spin < 0 ? -last_spin : last_spin)) / 10) % 10)),
                     dig(4'(((last_spin < 0 ? -last_spin : last_spin)) % 10)),
                     last_quality == 1 ? "  EARLY RELEASE " : last_quality == 2 ? "  LATE RELEASE  " : "                "};
                s_rom = 0;
                sch = cx < 40 ? (cx < 20 ? ch20(a, 5'(cx)) : ch20(b, 5'(cx - 20))) : " ";
            end
            if (!chaos && cx >= 60 && (stage == SETUP || stage == ROLL || stage == RESULT || stage == THINK)) begin
                logic [159:0] fr;
                fr = {"FRAME ", frame == 10 ? "10" : {" ", dig(frame)}, " BALL ", dig({2'd0, ball_no}), "     "};
                s_rom = 0;
                sch = ch20(fr, 5'(cx - 60));
                scol = 12'hFE3;
            end
        end
    end

    // ------------------------------------------------------------ big grid (2x)
    wire [5:0] bx = 6'(draw_x >> 4);
    wire [3:0] by = 4'(draw_y >> 5);
    wire [3:0] bgy = 4'(draw_y[4:1]) - 4'd2;
    logic [7:0] btxt;
    logic [11:0] bcol;
    wire [8:0] gc_big = goal_ch(6'(bx - 6'd10));
    logic b_rom, use_line;
    logic [5:0] b_line, b_col, c0, bc;
    logic [159:0] line;
    always_comb begin
        line = "                    "; c0 = 10; btxt = " "; bcol = 12'hFFF; b_rom = 0; b_line = 0; use_line = 0;
        if (spinner && stage != MENU) c0 = 13;
        bc = bx - c0;
        if (stage == MENU) begin
            if (by == 4'd10) begin b_rom = 1; b_line = T_MODE + 6'(mode); end
            else if (by == 4'd12) begin
                b_rom = 1;
                b_line = mode == 2'd2 ? T_CPU + 6'(cpu_level) : mode == 2'd3 ? T_START : T_TEN;
                bcol = menu_row == 1 ? (anim[4] ? 12'h6FF : 12'hAFF) : 12'h99A;
                if (mode == 2'd3 && bc == 6'd16) begin b_rom = 0; btxt = dig({1'b0, chaos_start} + 4'd1); end
            end
        end else if (stage == REPLAY && by == 4'd1 && anim[5]) begin
            line = "REPLAY              "; c0 = 1; bcol = 12'hF33; use_line = 1;
        end else if (stage == LINTRO) begin
            if (by == 4'd6) begin b_rom = 1; b_line = T_LNAMEC + 6'(clevel); end
            else if (by == 4'd8) begin
                bcol = 12'h8EF;
                if (gc_big[8]) btxt = gc_big[7:0];
                else begin b_rom = 1; b_line = T_GOAL + 6'(goal_kind); end
            end
        end else if (stage == LEND && by == 4'd9) begin
            bcol = lend_ok ? 12'hFD3 : 12'hBBC; use_line = 1;
            line = lend_ok ? (stars == 3 ? "      PERFECT!      " : stars == 2 ? "       GREAT!       " : "     LEVEL DONE     ") :
                   lives <= 1 ? "    OUT OF LIVES    " : {"    LIVES LEFT ", dig({2'b0, lives} - 4'd1), "    "};
        end else if (spinner && by == 4'd6) begin
            b_rom = 1; b_line = T_PU + 6'(shown_pu);
            bcol = spin_t >= 7'd40 ? (spin_t[2] ? 12'hFFF : 12'hFD3) : 12'hDCF;
        end
        b_col = bx - c0;
        if (use_line) btxt = ch20(line, 5'(bx - c0));
        if (bx < c0 || bx >= c0 + 20) begin b_rom = 0; btxt = " "; end
    end

    // ------------------------------------------------------------ 4x title layer + banner ribbon
    // 32x48 glyphs with a vertical three-tone gradient and a drop shadow; banners sit on a
    // translucent ribbon that wipes open from the centre with bright edge rules.
    logic [7:0] qch;
    logic [3:0] qrow;
    logic [2:0] qcol;
    logic qon, rib, rib_edge;
    logic [11:0] q_top, q_mid, q_bot, rib_tint, rib_rule;
    always_comb begin
        logic [159:0] ql;
        logic [9:0] y0, ry4, hw, dxc;
        logic [7:0] ra;
        logic banner_on;
        ql = "                    "; y0 = 10'd200; qon = 0; rib = 0; rib_edge = 0;
        q_top = 12'hFF8; q_mid = 12'hFD2; q_bot = 12'hDA0; rib_tint = 12'h640; rib_rule = 12'hFD2;
        banner_on = (stage == RESULT || stage == DROP) && banner != 0 && anim > 8'd2;
        case (banner)
            4'd1: ql = "      STRIKE!       ";
            4'd6: ql = "      TURKEY!       ";
            4'd8: ql = "      DOUBLE!       ";
            4'd11: ql = "     BULLSEYE!      ";
            4'd2: begin ql = "       SPARE!       "; q_top = 12'hDFF; q_mid = 12'h8EF; q_bot = 12'h4BE;
                        rib_tint = 12'h135; rib_rule = 12'h6DF; end
            4'd10: begin ql = "      CLEARED!      "; q_top = 12'hDFF; q_mid = 12'h8EF; q_bot = 12'h4BE;
                        rib_tint = 12'h135; rib_rule = 12'h6DF; end
            4'd3: begin ql = "       GUTTER       "; q_top = 12'hEEE; q_mid = 12'hBBC; q_bot = 12'h889;
                        rib_tint = 12'h222; rib_rule = 12'h99A; end
            4'd9: begin ql = "        MISS        "; q_top = 12'hEEE; q_mid = 12'hBBC; q_bot = 12'h889;
                        rib_tint = 12'h222; rib_rule = 12'h99A; end
            4'd7: begin ql = "       SPLIT!       "; q_top = 12'hFDB; q_mid = 12'hF95; q_bot = 12'hD62;
                        rib_tint = 12'h520; rib_rule = 12'hF85; end
            4'd5: begin ql = "      DROPPED!      "; q_top = 12'hFDB; q_mid = 12'hF95; q_bot = 12'hD62;
                        rib_tint = 12'h520; rib_rule = 12'hF85; end
            4'd4: begin ql = {"       ", dig(pins_this_ball), pins_this_ball == 1 ? " PIN        " : " PINS       ", " "};
                        q_top = 12'hFFF; q_mid = 12'hDDE; q_bot = 12'hAAB; rib_tint = 12'h223; rib_rule = 12'hAAB; end
            default: ;
        endcase
        if (stage == MENU || stage == OVER || stage == LINTRO || stage == LEND) begin
            q_top = 12'hFF8; q_mid = 12'hFD2; q_bot = 12'hDA0; rib_tint = 12'h640; rib_rule = 12'hFD2;
        end
        ra = anim;
        if (stage == MENU) begin ql = "   STRIKE  URBANA   "; y0 = 10'd40; qon = 1; end
        else if (stage == OVER) begin
            ql = chaos && chaos_win ? "    CHAOS MASTER    " : "     GAME  OVER     "; qon = 1; rib = 1;
        end else if (stage == LINTRO) begin
            ql = {"      LEVEL ", dig({1'b0, clevel} + 4'd1), "       "}; y0 = 10'd104; qon = anim > 8'd4;
        end else if (stage == LEND) begin
            ql = lend_ok ? "    LEVEL CLEAR     " : "     TRY  AGAIN     "; y0 = 10'd104; qon = 1;
            if (!lend_ok) begin q_top = 12'hEEE; q_mid = 12'hBBC; q_bot = 12'h889; end
        end else if (banner_on) begin
            qon = anim > 8'd8; rib = 1;
        end else if (spinner) begin                         // power-up spinner ribbon
            rib = 1; ra = {1'b0, spin_t}; rib_tint = 12'h315; rib_rule = 12'hC6F;
        end
        // ribbon: y 184..263, opens 40 px per frame each side
        hw = ra > 8'd8 || stage == OVER ? 10'd320 : 10'(ra) * 10'd40;
        dxc = draw_x >= 320 ? draw_x - 10'd320 : 10'd320 - draw_x;
        if (!(draw_y >= 184 && draw_y < 264 && dxc < hw)) rib = 0;
        rib_edge = rib && (draw_y < 187 || draw_y >= 261);
        ry4 = draw_y - y0;
        qrow = 4'(ry4 >> 2); qcol = draw_x[4:2];
        if (draw_y < y0 || ry4 >= 10'd48) qon = 0;
        qch = ch20(ql, 5'(draw_x >> 5));
        if (qch == " ") qon = 0;
    end

    // ------------------------------------------------------------ icons (hearts, power-ups, stars)
    logic ic_on;
    logic [3:0] ic_id, ic_y, ic_x;
    always_comb begin
        ic_on = 0; ic_id = 0; ic_y = draw_y[3:0]; ic_x = draw_x[3:0];
        if (cpanel && draw_y < 16 && draw_x >= 560 && draw_x < 620) begin     // lives
            logic [9:0] o;
            logic [1:0] h;
            o = draw_x - 10'd560;
            h = o < 20 ? 2'd0 : o < 40 ? 2'd1 : 2'd2;
            ic_x = 4'(o - 10'(h) * 10'd20);
            ic_on = o - 10'(h) * 10'd20 < 16;
            ic_id = h < lives ? 4'd0 : 4'd1;
        end
        if (cpanel && draw_y >= 32 && draw_y < 48 && draw_x >= 8 && draw_x < 24 && shown_pu != 0) begin
            ic_on = 1; ic_id = 4'(shown_pu) + 4'd1; ic_x = 4'(draw_x - 10'd8);
        end
        if (spinner && draw_y >= 192 && draw_y < 224 && draw_x >= 168 && draw_x < 200 && shown_pu != 0) begin
            ic_on = 1; ic_id = 4'(shown_pu) + 4'd1; ic_y = 4'((draw_y - 10'd192) >> 1); ic_x = 4'((draw_x - 10'd168) >> 1);
        end
        if (stage == LEND && lend_ok && draw_y >= 196 && draw_y < 228) begin  // stars pop in one by one
            for (int k = 0; k < 3; k++) begin
                logic [9:0] x0;
                x0 = 10'd248 + 10'(k) * 10'd56;
                if (draw_x >= x0 && draw_x < x0 + 10'd32 && anim > 8'(20 + 12 * k)) begin
                    ic_on = 1; ic_id = 2'(k) < stars ? 4'd9 : 4'd10;
                    ic_y = 4'((draw_y - 10'd196) >> 1); ic_x = 4'((draw_x - x0) >> 1);
                end
            end
        end
    end
    function automatic logic [11:0] icon_pal(input logic [3:0] i);
        case (i)
            4'd1: return 12'h111; 4'd2: return 12'hFFF; 4'd3: return 12'hBBC; 4'd4: return 12'hE23;
            4'd5: return 12'h912; 4'd6: return 12'hFD3; 4'd7: return 12'hF82; 4'd8: return 12'h48F;
            4'd9: return 12'h235; 4'd10: return 12'h6EF; 4'd11: return 12'h4D6; 4'd12: return 12'hA5E;
            4'd13: return 12'h556; 4'd14: return 12'hF9A; default: return 12'hFFB;
        endcase
    endfunction

    // ------------------------------------------------------------ mode cards (menu)
    // centre card: 2x screenshot on a gold-edged card; neighbours: 1x, dimmed; slide on change
    logic th_on, th_dim, cd_fill, cd_edge;
    logic [1:0] th_card;
    logic [14:0] th_addr;
    logic [11:0] cd_col;
    always_comb begin
        logic signed [10:0] x, y, off, s, cl, tx, ty;
        th_on = 0; th_dim = 0; cd_fill = 0; cd_edge = 0; th_card = mode; th_addr = 0; cd_col = 12'hFC3;
        x = $signed({1'b0, draw_x}); y = $signed({1'b0, draw_y});
        s = anim < 8'd8 ? $signed({3'b0, 8'd8 - anim}) <<< 4 : 11'sd0;
        off = card_dir ? s : -s;
        tx = 0; ty = 0;
        if (stage == MENU) begin
            cl = x - off;                                   // card-relative x
            if (cl >= 216 && cl < 424 && y >= 142 && y < 360) begin
                cd_fill = 1;
                cd_edge = cl < 219 || cl >= 421 || y < 145 || y >= 357;
                cd_col = menu_row == 0 ? (anim[4] ? 12'hFE6 : 12'hFC3) : 12'hB92;
                if (cl >= 224 && cl < 416 && y >= 150 && y < 294) begin
                    th_on = 1; tx = (cl - 11'sd224) >>> 1; ty = (y - 11'sd150) >>> 1;
                end
            end else if (y >= 184 && y < 260 && ((cl >= 78 && cl < 178) || (cl >= 462 && cl < 562))) begin
                logic right;
                right = cl >= 462;
                cd_fill = 1; cd_col = 12'h667;
                cd_edge = 1;
                th_card = right ? mode + 2'd1 : mode - 2'd1;
                if (y >= 186 && y < 258 && ((cl >= 80 && cl < 176) || (cl >= 464 && cl < 560))) begin
                    th_on = 1; th_dim = 1; cd_edge = 0;
                    tx = right ? cl - 11'sd464 : cl - 11'sd80; ty = y - 11'sd186;
                end
            end
        end
        th_addr = 15'({th_card, 13'd0}) - 15'({th_card, 8'd0}) * 15'd5 + 15'(ty) * 15'd96 + 15'(tx);   // card*6912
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
        if (stage == ROLL || stage == REPLAY) begin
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
                if (draw_x >= px - 4 && draw_x < px + 4 && draw_y >= py - 4 && draw_y < py + 4) begin
                    mmode = 1; mcol = standing[i] ? 12'hFFF : 12'h533;
                end
            end
        end
    end

    // ------------------------------------------------------------ pipeline
    logic [5:0] a_sg, a_bg, ta_q, tb_q;
    logic [3:0] a_sy, a_by, ic_q, th_q;
    logic [2:0] a_sx, a_bx;
    logic a_sv, a_bv, a_sp, a_line, a_srom, a_brom, a_ic, a_th, a_thdim, a_cfill, a_cedge, a_dark;
    logic [11:0] a_scol, a_bcol, a_mcol, a_stint, a_ccol;
    logic [1:0] a_mmode, a_card;
    logic [5:0] a_qg;
    logic [3:0] a_qrow;
    logic [2:0] a_qcol;
    logic a_qon, a_rib, a_rib_edge;
    logic [11:0] a_qt, a_qm, a_qb, a_rt, a_rr;
    always_ff @(posedge clk) begin                        // block ROMs (valid n+1)
        ta_q <= TXT[{s_line, s_col}];
        tb_q <= TXT[{b_line, b_col}];
        ic_q <= ICON[{ic_id, ic_y, ic_x}];
        th_q <= THUMB[th_addr];
    end
    always_ff @(posedge clk) begin                        // 4x layer, stage A
        a_qg <= gid(qch); a_qrow <= qrow; a_qcol <= qcol; a_qon <= qon;   // (a_qg: shadow port only)
        a_rib <= rib; a_rib_edge <= rib_edge;
        a_qt <= q_top; a_qm <= q_mid; a_qb <= q_bot; a_rt <= rib_tint; a_rr <= rib_rule;
    end
    always_ff @(posedge clk) begin                        // stage A (valid n+1)
        a_sg <= gid(sch); a_sy <= gy; a_sx <= draw_x[2:0]; a_sv <= gy < 12 && (s_rom || sch != " ");
        a_srom <= s_rom;
        // the 2x and 4x layers never overlap (different rows / stages): they share one glyph port
        a_bg <= gid(qon ? qch : btxt); a_by <= qon ? qrow : bgy; a_bx <= qon ? qcol : draw_x[3:1];
        a_brom <= !qon && b_rom;
        a_bv <= qon || (bgy < 12 && (b_rom || btxt != " ") && draw_y[4:1] >= 2);
        a_sp <= spanel; a_scol <= scol; a_bcol <= bcol; a_stint <= stint;
        a_mmode <= mmode; a_mcol <= mcol;
        a_ic <= ic_on; a_th <= th_on; a_thdim <= th_dim; a_card <= th_card;
        a_cfill <= cd_fill; a_cedge <= cd_edge; a_ccol <= cd_col;
        a_dark <= stage == MENU || stage == LINTRO || stage == LEND;     // dim the whole scene behind cards
        a_line <= show_sb && ry < 5'(sb_rows) && ((draw_x >= 64 && draw_x < 624 && (draw_x - 10'd64) % 56 == 0) ||
                  (draw_y[3:0] == 0 && ry != 0 && (ry == 1 || ry == 3)));
    end
    logic b_s, b_b;
    logic [1:0] b_mode;
    logic [11:0] b_rgb;
    always_ff @(posedge clk) begin                        // stage B (valid n+2)
        logic sbit, bbit, qbit, qsh;
        logic [5:0] sg, bg;
        logic [11:0] tc;
        sg = a_srom ? ta_q : a_sg;
        bg = a_brom ? tb_q : a_bg;
        sbit = a_sv && sg != 6'd36 && glyph[10'(sg) * 10'd12 + 10'(a_sy)][3'd7 - a_sx];
        bbit = a_bv && bg != 6'd36 && glyph[10'(bg) * 10'd12 + 10'(a_by)][3'd7 - a_bx];
        qbit = a_qon && bbit;
        if (a_qon) bbit = 0;
        qsh  = a_qon && a_qrow != 0 && a_qcol != 0 &&
               glyph[10'(a_qg) * 10'd12 + 10'(a_qrow - 1'b1)][3'd7 - (a_qcol - 1'b1)];
        tc = TPAL[{a_card, th_q}];
        b_mode <= 0; b_rgb <= 0;
        if (a_dark) b_mode <= 2;
        if (a_cfill) begin b_mode <= 1; b_rgb <= a_cedge ? a_ccol : 12'h123; end
        if (a_th) begin b_mode <= 1; b_rgb <= a_thdim ? {1'b0, tc[11:9], 1'b0, tc[7:5], 1'b0, tc[3:1]} : tc; end
        if (a_sp) begin b_mode <= a_stint != 0 ? 2'd1 : 2'd2; b_rgb <= a_stint; end
        if (a_rib) begin b_mode <= a_rib_edge ? 2'd1 : 2'd3; b_rgb <= a_rib_edge ? a_rr : a_rt; end
        if (a_line) begin b_mode <= 1; b_rgb <= 12'h99A; end
        if (a_mmode != 0) begin b_mode <= a_mmode; b_rgb <= a_mcol; end
        if (a_ic && ic_q != 0) begin b_mode <= 1; b_rgb <= icon_pal(ic_q); end
        if (sbit) begin b_mode <= 1; b_rgb <= a_scol; end
        if (bbit) begin b_mode <= 1; b_rgb <= a_bcol; end
        if (qsh && !qbit) begin b_mode <= 1; b_rgb <= 12'h101; end
        if (qbit) begin b_mode <= 1; b_rgb <= a_qrow < 4 ? a_qt : a_qrow < 8 ? a_qm : a_qb; end
    end
    logic [1:0] c_mode;
    logic [11:0] c_rgb;
    always_ff @(posedge clk) begin                        // delay to n+4
        c_mode <= b_mode; c_rgb <= b_rgb;
        hud_mode <= c_mode; hud_rgb <= c_rgb;
    end
endmodule
