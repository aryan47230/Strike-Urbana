// AI-assisted Strike-Urbana v2 HUD overlay. Cite per course policy.
// Rewritten by hand by the team: gid, ch20, dig, lvl2, bcd7, goal_ch, icon_pal, the scoreboard frame-column decode,
// the power and spin meters, the pin map and the output delay. Everything else in this file is AI-assisted.
// Text layers from the 8x12 font ROM: a small 8x16 grid (scoreboard, chaos panel, info line),
// a 2x 16x32 grid (card names, options, level cards) and a 4x title / banner layer, plus
// power/spin meters, a pin map, 16x16 icons (hearts, power-ups, stars) and the mode cards.
// rev11: fixed sentences come from a text ROM in block RAM (assets/hud_text.mem, built by
// assets/make_hud_assets.py) instead of LUT string multiplexers; only numbers are generated.
// Mode cards show a 96x72 screenshot of each mode (assets/hud_thumb.mem, 16 colours each,
// built from simulated frames by assets/make_mode_cards.py).
// Output is valid four clocks after draw_x/draw_y (matches bowling_renderer).
module bowling_hud #(
    parameter ASSET_DIR = "assets/"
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
    input  logic [3:0] clevel, chaos_start,
    input  logic [1:0] lives,
    input  logic [3:0] cshot,
    input  logic [6:0] cprog, last_pts,
    input  logic [2:0] pk,                       // this level's pickup (0 none)
    input  logic picked,
    input  logic [5:0] pk_t,                     // frames since the pickup was grabbed
    input  logic jump_en, jumped,
    input  logic lend_ok, chaos_win,
    input  logic [1:0] stars,
    input  logic [11:0] level_stars,             // rev16: best stars per Chaos level (menu)
    input  logic quit_open, quit_sel,            // rev16b quit popup
    input  logic [1:0] set_row, bright,          // rev16b settings screen
    input  logic [2:0] volume,
    input  logic music_on, sfx_on,
    input  logic [1:0] goal_kind,
    input  logic [6:0] goal,
    input  logic [3:0] shots,
    input  logic signed [2:0] wind,
    output logic [1:0] hud_mode,
    output logic [11:0] hud_rgb
);
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8, LINTRO = 9, LEND = 10, SETTINGS = 11;
    // text ROM line numbers (assets/make_hud_assets.py)
    localparam logic [5:0] T_MENU = 1, T_NONUN = 2, T_SWING = 3, T_AIM = 4, T_THINK = 5, T_REPLAY = 6,
                           T_OVER = 7, T_DROP = 8, T_LSTART = 9, T_LCONT = 10, T_LNAME = 12,
                           T_HINT = 22, T_PU = 32, T_GOAL = 38, T_MODE = 40, T_MDESC = 44, T_CPU = 48,
                           T_START = 51, T_TEN = 52, T_LNAMEC = 54, T_SETFOOT = 11, T_QFOOT = 53;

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

    function automatic logic [5:0] gid(
        input logic [7:0] c
    );
        logic [5:0] index;

        index = 6'd36;

        case (c[7:4])
            4'h3: begin
                if (c[3:0] <= 9)
                    index = 6'(c[3:0]);
            end

            4'h4, 4'h5: begin
                if (c >= 8'h41 && c <= 8'h5A)
                    index = 6'(c - 8'h37);
            end

            default: ;
        endcase

        case (c)
            8'h2D: index = 37;
            8'h21: index = 38;
            8'h2F: index = 39;
            8'h2E: index = 40;
            8'h3A: index = 41;
            8'h3E: index = 42;
            8'h3C: index = 43;
            8'h2B: index = 44;
            default: ;
        endcase

        return index;
    endfunction


    function automatic logic [7:0] ch20(
        input logic [159:0] s,
        input logic [4:0] i
    );
        logic [159:0] shifted;

        shifted = s << (8 * i);

        if (i >= 20)
            return 8'h20;

        return shifted[159:152];
    endfunction


    function automatic logic [7:0] dig(
        input logic [3:0] d
    );
        return {4'h3, d};
    endfunction


    function automatic logic [15:0] lvl2(
        input logic [3:0] l
    );
        logic [7:0] first_char;
        logic [7:0] second_char;

        first_char = dig(l + 4'd1);
        second_char = 8'h20;

        if (l >= 9) begin
            first_char = 8'h31;
            second_char = 8'h30;
        end

        return {first_char, second_char};
    endfunction


    function automatic logic [11:0] bcd7(
        input logic [6:0] v
    );
        logic [11:0] result;

        result = 12'd0;

        for (int bit_index = 6; bit_index >= 0; bit_index--) begin

            for (int digit_index = 0; digit_index < 3; digit_index++) begin

                if (result[digit_index*4 +: 4] >= 5)
                    result[digit_index*4 +: 4] =
                        result[digit_index*4 +: 4] + 4'd3;

            end

            result = {result[10:0], v[bit_index]};

        end

        return result;
    endfunction


    function automatic logic [8:0] goal_ch(
        input logic [5:0] col
    );
        logic [11:0] digits;
        logic [5:0] shot_column;
        logic [8:0] character;

        digits = bcd7(goal);
        character = 9'd0;

        shot_column = goal_kind[0] ? 6'd12 : 6'd13;

        if (col == shot_column)
            character = {1'b1, dig(shots)};

        else if (goal_kind[0]) begin
            if (col == 7)
                character = {1'b1, dig(digits[3:0])};
        end

        else begin
            case (col)
                6'd7: character = {
                    1'b1,
                    digits[7:4] == 0
                        ? 8'h20
                        : dig(digits[7:4])
                };

                6'd8: character = {
                    1'b1, dig(digits[3:0])
                };

                default: ;
            endcase
        end

        return character;
    endfunction

    wire cpanel = chaos && stage != MENU;
    wire pk_pop = chaos && picked && pk_t < 6'd60 && (stage == ROLL || stage == RESULT);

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
        k = cx - 7'd8;
        f = 4'd15;
        sub = 4'd0;

        for (int j = 0; j < 10; j++) begin
            if (cx >= 8 + 7*j && cx < 15 + 7*j) begin
                f = 4'(j);
                sub = 4'(cx - (8 + 7*j));
            end
        end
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
                if (cx >= 1 && cx < 9) begin
                    logic [63:0] lt;
                    lt = {"LEVEL ", lvl2(clevel)};
                    sch = lt[8*(8 - (cx - 1)) - 1 -: 8]; scol = 12'hFC3;
                end else if (cx >= 10 && cx < 30) begin
                    s_rom = 1; s_line = T_LNAME + 6'(clevel); s_col = 6'(cx - 7'd10); scol = 12'hFFF;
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
                    pt = {goal_kind == 2'd0 ? "NOW " : "GOT ",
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
                if (pk != 0 && cx >= 4 && cx < 17) begin             // the level's power-up: grey until grabbed
                    s_rom = 1; s_line = T_PU + 6'(pk); s_col = 6'(cx - 7'd4);
                    scol = picked ? 12'hFD3 : 12'h99A;
                end else if (jump_en && cx >= 22 && cx < 34) begin
                    logic [95:0] jl;
                    jl = jumped ? " JUMP USED  " : nunchuk_valid ? " Z TO JUMP  " : "BTN1 TO JUMP";
                    sch = jl[8*(12 - (cx - 22)) - 1 -: 8]; scol = jumped ? 12'h99A : 12'h8EF;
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
            s_rom = 1; s_col = 6'(cx - 7'd20); scol = 12'hBCE;
            // Chaos: describe the selected start level (lines 28..31 and 60..61)
            s_line = mode != 2'd3 ? T_MDESC + 6'(mode) : chaos_start < 4 ? 6'd28 + 6'(chaos_start) : 6'd56 + 6'(chaos_start);
        end
        // info line (row 28)
        if (ry == 5'd28) begin
            logic [5:0] il;
            spanel = 1;
            scol = 12'hFFF;
            il = 0;
            case (stage)
                MENU:   il = T_MENU;
                SETTINGS: il = T_SETFOOT;
                SETUP:  il = cpu_turn ? 6'd0 : !nunchuk_valid ? T_NONUN :
                             sw_state != 0 ? T_SWING : T_AIM;
                THINK:  il = T_THINK;
                REPLAY: il = T_REPLAY;
                OVER:   il = T_OVER;
                DROP:   il = T_DROP;
                LINTRO: il = T_LSTART;
                LEND:   il = T_LCONT;
                default: il = 0;
            endcase
            // the centred prompts (level cards) use the middle 40 columns
            if (il == T_LSTART || il == T_LCONT) begin
                if (cx >= 20 && cx < 60) begin s_rom = 1; s_line = il; s_col = 6'(cx - 7'd20); end
            end else if (cx < (stage == MENU || stage == SETUP ? 7'd60 : 7'd40)) begin s_rom = 1; s_line = il; s_col = 6'(cx); end
            if (quit_open) begin
                s_rom = cx < 40; s_line = T_QFOOT; s_col = 6'(cx); sch = " ";
            end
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
    wire [15:0] cs2 = lvl2(chaos_start);
    logic b_rom, use_line;
    logic [5:0] b_line, b_col, c0, bc;
    logic [159:0] line;
    always_comb begin
        line = "                    "; c0 = 10; btxt = " "; bcol = 12'hFFF; b_rom = 0; b_line = 0; use_line = 0;
        if (pk_pop) c0 = pk == 3'd1 ? 6'd16 : 6'd15;         // centre the 2x power-up name
        bc = bx - c0;
        if (stage == MENU) begin
            if (by == 4'd10) begin b_rom = 1; b_line = T_MODE + 6'(mode); end
            else if (by == 4'd12) begin
                b_rom = 1;
                b_line = mode == 2'd2 ? T_CPU + 6'(cpu_level) : mode == 2'd3 ? T_START : T_TEN;
                bcol = menu_row == 1 ? (anim[4] ? 12'h6FF : 12'hAFF) : 12'h99A;
                if (mode == 2'd3 && bc == 6'd16) begin b_rom = 0; btxt = cs2[15:8]; end
                if (mode == 2'd3 && bc == 6'd17) begin b_rom = 0; btxt = cs2[7:0]; end
            end
        end else if (stage == SETTINGS && (by == 4'd4 || by == 4'd6 || by == 4'd8 || by == 4'd10)) begin
            logic [1:0] k;
            logic [23:0] v3;
            k = 2'((by - 4'd4) >> 1);
            v3 = k == 2'd0 ? {" ", dig({2'd0, bright} + 4'd1), " "} : k == 2'd1 ? {" ", dig({1'd0, volume}), " "} :
                 k == 2'd2 ? (music_on ? " ON" : "OFF") : (sfx_on ? " ON" : "OFF");
            line = k == 2'd0 ? {"BRIGHTNESS     <", v3, ">"} : k == 2'd1 ? {"VOLUME         <", v3, ">"} :
                   k == 2'd2 ? {"MUSIC          <", v3, ">"} : {"SOUND EFFECTS  <", v3, ">"};
            use_line = 1; c0 = 10;
            bcol = k == set_row ? (anim[4] ? 12'hFE6 : 12'hFC3) : 12'hBBC;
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
        end else if (pk_pop && by == 4'd3) begin
            b_rom = 1; b_line = T_PU + 6'(pk); bcol = pk_t[2] ? 12'hFFF : 12'hFD3;
        end
        if (quit_open) begin                                 // quit popup overrides the 2x layer
            b_rom = 0; use_line = 0; btxt = " "; c0 = 10;
            if (by == 4'd6) begin line = "     EXIT GAME      "; use_line = 1; bcol = 12'hFFF; end
            else if (by == 4'd8) begin
                line = quit_sel ? "   > YES <    NO    " : "     YES    > NO <  ";
                use_line = 1;
                bcol = (bx < 6'd20) == quit_sel ? (anim[3] ? 12'hFE6 : 12'hFC3) : 12'h99A;
            end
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
            4'd12: begin ql = "      BLOCKED!      "; q_top = 12'hEEE; q_mid = 12'hBBC; q_bot = 12'h889;
                        rib_tint = 12'h222; rib_rule = 12'h99A; end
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
        else if (stage == SETTINGS) begin ql = "      SETTINGS      "; y0 = 10'd40; qon = 1; end
        else if (stage == OVER) begin
            ql = chaos && chaos_win ? "    CHAOS MASTER    " : "     GAME  OVER     "; qon = 1; rib = 1;
        end else if (stage == LINTRO) begin
            ql = {"      LEVEL ", lvl2(clevel), "      "}; y0 = 10'd104; qon = anim > 8'd4;
        end else if (stage == LEND) begin
            ql = lend_ok ? "    LEVEL CLEAR     " : "     TRY  AGAIN     "; y0 = 10'd104; qon = 1;
            if (!lend_ok) begin q_top = 12'hEEE; q_mid = 12'hBBC; q_bot = 12'h889; end
        end else if (banner_on) begin
            qon = anim > 8'd8; rib = 1;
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
        if (quit_open) begin qon = 0; rib = 0; rib_edge = 0; end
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
        if (cpanel && draw_y >= 32 && draw_y < 48 && draw_x >= 8 && draw_x < 24 && pk != 0) begin
            ic_on = 1; ic_id = 4'(pk) + 4'd1; ic_x = 4'(draw_x - 10'd8);
        end
        if (stage == MENU && mode == 2'd3 && draw_y >= 424 && draw_y < 440 && draw_x >= 280 && draw_x < 360) begin
            // rev16b: the selected start level's best stars (3 stars, 32 px apart)
            logic [6:0] o;
            logic [1:0] k;
            o = 7'(draw_x - 10'd280);
            k = 2'(o >> 5);
            if (o[4] == 1'b0) begin
                ic_on = 1; ic_x = o[3:0]; ic_y = 4'(draw_y - 10'd424);
                ic_id = k < level_stars[2*chaos_start +: 2] ? 4'd9 : 4'd10;
            end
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
        if (quit_open) ic_on = 0;                          // rev19: popup hides every icon, level-end stars too
    end
    function automatic logic [11:0] icon_pal(
        input logic [3:0] i
    );
        localparam logic [191:0] PALETTE = {
            12'hFFB, 12'hF9A, 12'h556, 12'hA5E,
            12'h4D6, 12'h6EF, 12'h235, 12'h48F,
            12'hF82, 12'hFD3, 12'h912, 12'hE23,
            12'hBBC, 12'hFFF, 12'h111, 12'hFFB
        };

        return PALETTE[12*i +: 12];
    endfunction

    // ------------------------------------------------------------ mode cards (menu)
    // centre card: 2x screenshot on a gold-edged card; neighbours: 1x, dimmed; slide on change
    logic th_on, th_dim, cd_fill, cd_edge;
    logic [1:0] th_card;
    logic [14:0] th_addr;
    logic [11:0] cd_col;
    always_comb begin
        logic signed [10:0] x, y, off, s, cl, tx, ty;
        logic [9:0] sy_r;
        th_on = 0; th_dim = 0; cd_fill = 0; cd_edge = 0; th_card = mode; th_addr = 0; cd_col = 12'hFC3;
        sy_r = 10'(draw_y - 10'd120);                     // settings card row offset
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
        if (stage == SETTINGS && x >= 144 && x < 496 && y >= 120 && y < 376 && sy_r[5:0] < 6'd48) begin
            logic [1:0] k;
            k = sy_r[7:6];
            cd_fill = 1;
            cd_edge = x < 147 || x >= 493 || sy_r[5:0] < 6'd3 || sy_r[5:0] >= 6'd45;
            cd_col = k == set_row ? (anim[4] ? 12'hFE6 : 12'hFC3) : 12'h667;
        end
        if (quit_open) begin
            th_on = 0; cd_fill = 0;
            if (x >= 176 && x < 464 && y >= 168 && y < 304) begin
                cd_fill = 1; cd_col = 12'hFC3;
                cd_edge = x < 179 || x >= 461 || y < 171 || y >= 301;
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

            logic [9:0] local_x, local_y;
            logic [9:0] height;
            logic signed [10:0] spin;
            logic signed [10:0] left_edge, right_edge;
            logic signed [10:0] screen_x;

            local_x = draw_x - 10'd600;
            local_y = draw_y - 10'd176;

            height = 10'd259 - local_y;

            if (local_x < 16 && local_y < 260) begin

                mmode = 2;

                if (local_x >= 2 && local_x <= 13 &&
                    local_y >= 2 &&
                    height < (10'(power_live) << 2)) begin

                    mmode = 1;
                    mcol = 12'h3E5;

                    if (height > 130)
                        mcol = 12'hFD2;

                    if (height > 200)
                        mcol = 12'hF33;

                end
            end

            spin = 11'(roll_live >>> 1);
            screen_x = $signed({1'b0, draw_x});

            left_edge = 11'sd320;
            right_edge = 11'sd320;

            if (spin < 0)
                left_edge = left_edge + spin;
            else
                right_edge = right_edge + spin;

            if (draw_y >= 420 && draw_y < 428 &&
                draw_x >= 256 && draw_x < 384) begin

                mmode = 2;

                if (screen_x >= left_edge &&
                    screen_x <= right_edge) begin

                    mmode = 1;

                    mcol = screen_x == 320
                         ? 12'hFFF
                         : 12'h6CF;

                end
            end
        end


        if (stage == ROLL || stage == REPLAY) begin

            for (int row = 0; row < 4; row++) begin

                for (int col = 0; col <= row; col++) begin

                    logic [9:0] px, py;
                    logic [3:0] pin_index;
                    logic [9:0] local_x, local_y;

                    px = 10'(594 - 8*row + 16*col);
                    py = 10'(64 - 12*row);

                    pin_index = 4'(row*(row+1)/2 + col);

                    local_x = draw_x - (px - 10'd4);
                    local_y = draw_y - (py - 10'd4);

                    if (local_x < 8 && local_y < 8) begin

                        mmode = 1;

                        mcol = standing[pin_index]
                             ? 12'hFFF
                             : 12'h533;

                    end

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
        a_dark <= stage == MENU || stage == LINTRO || stage == LEND || stage == SETTINGS || quit_open;  // dim the scene behind cards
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
    logic [13:0] pixel_delay [0:1];

    always_ff @(posedge clk) begin

        pixel_delay[0] <= {b_mode, b_rgb};

        for (int i = 1; i < 2; i++)
            pixel_delay[i] <= pixel_delay[i-1];

    end

    assign {hud_mode, hud_rgb} = pixel_delay[1];
endmodule
