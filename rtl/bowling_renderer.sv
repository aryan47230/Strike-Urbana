// AI-assisted Strike-Urbana v2 renderer, rewritten by the team with AI assistance. Cite per course policy.
module bowling_renderer
    import bowling_pkg::*;
#(
    parameter int HZ = 60
) (
    input  logic clk, rst,
    input  logic [9:0] draw_x, draw_y,
    input  logic frame_ce,
    input  logic hold,

    input  logic signed [31:0] ball_x, ball_y,
    input  logic ball_active, gutter,
    input  logic signed [15:0] spin_q,
    input  logic signed [31:0] pin_x [0:9],
    input  logic signed [31:0] pin_y [0:9],
    input  logic [2:0]  pin_state [0:9],
    input  logic [11:0] pin_tilt [0:9],
    input  logic signed [15:0] pin_ux [0:9],
    input  logic signed [15:0] pin_uy [0:9],

    input  logic [3:0] stage,
    input  logic signed [31:0] cam_y,
    input  logic [15:0] cam_h,
    input  logic signed [31:0] bowler_x,
    input  logic signed [6:0]  aim,
    input  logic signed [31:0] oil_end,
    input  logic aim_show,
    input  logic [1:0] ball_color,
    input  logic [1:0] sw_state,
    input  logic [7:0] anim,

    input  logic chaos, narrow, iron,
    input  logic signed [23:0] ball_z,
    input  logic signed [31:0] ball2_x, ball2_y,
    input  logic ball2_active, picked,
    input  logic [2:0] pk,
    input  logic [5:0] pk_y,
    input  logic signed [5:0] pk_x,
    input  chaos_wall_t wall0, wall1,
    input  logic signed [31:0] wall_x [0:1],
    input  logic [5:0] ramp_y,
    input  logic signed [5:0] ramp_x,
    input  logic [2:0] hz_ta, hz_tb,
    input  logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1,
    output logic [9:0] standing_view,

    input  logic [1:0]  hud_mode,
    input  logic [11:0] hud_rgb,
    output logic [3:0] red, green, blue
);
    localparam int LAT = 5;
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8;
    localparam logic signed [31:0] HZ16   = 32'(HZ * 16);
    localparam logic signed [31:0] CX16   = 32'sd5120;
    localparam logic signed [31:0] IN1    = 32'sd65536;
    localparam logic signed [31:0] D_MIN  = 32'sd786432;
    localparam logic signed [31:0] BACK_Y = 32'(DECK_END) + 32'sd1966080;
    localparam logic signed [31:0] U_MID  = 32'sd2064384;
    localparam logic signed [31:0] KEY_MAX = 32'sh7FFF_FFFF;
    localparam logic signed [31:0] ONE24  = 32'sd16777216;
    localparam logic [2:0] PS_STANDING = 0, PS_WOBBLE = 1, PS_OFF = 4;

    localparam logic [5:0] PROF [0:63] = '{16, 19, 22, 24, 25, 26, 28, 30, 32, 33, 34, 34, 35, 35, 36, 37,
        38, 38, 38, 38, 37, 37, 36, 35, 35, 34, 34, 33, 32, 30, 28, 26, 24, 23, 23, 22, 20, 18, 16, 15,
        15, 15, 15, 15, 15, 16, 18, 19, 19, 20, 20, 20, 20, 20, 19, 17, 16, 15, 10, 6, 0, 0, 0, 0};
    localparam logic signed [15:0] SIN64 [0:63] = '{0, 1606, 3196, 4756, 6270, 7723, 9102, 10394,
        11585, 12665, 13623, 14449, 15137, 15679, 16069, 16305, 16384, 16305, 16069, 15679, 15137,
        14449, 13623, 12665, 11585, 10394, 9102, 7723, 6270, 4756, 3196, 1606, 0, -1606, -3196, -4756,
        -6270, -7723, -9102, -10394, -11585, -12665, -13623, -14449, -15137, -15679, -16069, -16305,
        -16384, -16305, -16069, -15679, -15137, -14449, -13623, -12665, -11585, -10394, -9102, -7723,
        -6270, -4756, -3196, -1606};
    localparam logic [15:0] TSIN [0:63] = '{0, 408, 817, 1224, 1631, 2037, 2442, 2845, 3246, 3646, 4043,
        4437, 4829, 5218, 5604, 5986, 6364, 6739, 7109, 7475, 7836, 8192, 8543, 8889, 9229, 9564, 9893,
        10215, 10531, 10841, 11144, 11440, 11729, 12010, 12284, 12551, 12810, 13060, 13303, 13537,
        13763, 13980, 14189, 14389, 14580, 14761, 14934, 15097, 15251, 15396, 15531, 15656, 15772,
        15877, 15973, 16059, 16135, 16201, 16257, 16303, 16338, 16364, 16379, 16384};

    wire [9:0] ny = draw_y == 10'd524 ? 10'd0 : draw_y + 1'b1;

    logic signed [31:0] s_bx, s_by, s_camy, s_h16, s_bowler, s_oil;
    logic s_bact, s_gut, s_aimshow;
    logic signed [7:0] s_spin;
    logic signed [6:0] s_aim;
    logic [3:0] s_stage;
    logic [1:0] s_sw, s_color;
    logic [7:0] s_anim;
    logic s_chaos, s_narrow, s_iron, s_picked, s_b2act;
    logic [2:0] s_pk, s_ta, s_tb;
    logic [5:0] s_pky, s_ry;
    logic signed [5:0] s_pkx, s_rx;
    logic signed [23:0] s_bz;
    logic signed [31:0] s_b2x, s_b2y, s_wx [0:1];
    chaos_wall_t s_w [0:1];
    wire s_big = s_picked && s_pk == 3'(PK_BIG);
    wire s_rails = s_picked && s_pk == 3'(PK_RAILS);
    wire s_pwr = s_picked && s_pk != 3'(PK_SPLIT);
    wire s_steel = s_chaos && s_iron && !(s_picked && s_pk == 3'(PK_HEAVY));
    logic [5:0] s_a0, s_a1, s_b0, s_b1;
    logic signed [31:0] s_px [0:9], s_py [0:9];
    logic [2:0]  s_ps [0:9];
    logic [11:0] s_pt [0:9];
    logic signed [15:0] s_ux [0:9], s_uy [0:9];
    logic [7:0] fcnt;
    logic [13:0] phase;
    logic signed [31:0] last_by;
    logic setup_go;

    always_ff @(posedge clk) begin
        setup_go <= 0;
        if (rst) begin
            fcnt <= 0; phase <= 0; last_by <= 0;
            s_stage <= MENU; s_camy <= -32'sd9437184; s_h16 <= 32'sd3932160; s_bact <= 0;
            for (int i = 0; i < 10; i++) s_ps[i] <= PS_OFF;
        end else if (frame_ce) begin
            setup_go <= 1;
            fcnt <= fcnt + 1'b1;
            if (!hold) begin
                logic signed [31:0] dy;
                s_bx <= ball_x; s_by <= ball_y; s_bact <= ball_active; s_gut <= gutter;
                s_spin <= 8'(spin_q >>> 8);
                s_camy <= cam_y; s_h16 <= {8'd0, cam_h, 8'd0};
                s_bowler <= bowler_x; s_aim <= aim; s_oil <= oil_end; s_aimshow <= aim_show;
                s_stage <= stage; s_sw <= sw_state; s_color <= ball_color; s_anim <= anim;
                s_chaos <= chaos; s_narrow <= narrow; s_iron <= iron; s_picked <= picked; s_pk <= pk; s_pky <= pk_y; s_pkx <= pk_x;
                s_bz <= ball_z; s_b2x <= ball2_x; s_b2y <= ball2_y; s_b2act <= ball2_active;
                s_w[0] <= wall0; s_w[1] <= wall1; s_wx[0] <= wall_x[0]; s_wx[1] <= wall_x[1];
                s_ry <= ramp_y; s_rx <= ramp_x;
                s_ta <= hz_ta; s_tb <= hz_tb; s_a0 <= hz_a0; s_a1 <= hz_a1; s_b0 <= hz_b0; s_b1 <= hz_b1;
                for (int i = 0; i < 10; i++) begin
                    s_px[i] <= pin_x[i]; s_py[i] <= pin_y[i]; s_ps[i] <= pin_state[i];
                    s_pt[i] <= pin_tilt[i]; s_ux[i] <= pin_ux[i]; s_uy[i] <= pin_uy[i];
                end
                dy = ball_y - last_by;
                last_by <= ball_y;
                if (ball_active && dy > 0 && dy < 32'sd2621440)
                    phase <= phase + 14'((dy >>> 7) + (dy >>> 10) + (dy >>> 11));
            end
        end
    end
    always_comb for (int i = 0; i < 10; i++) standing_view[i] = s_ps[i] == PS_STANDING || s_ps[i] == PS_WOBBLE;

    typedef struct packed {
        logic [9:0] e_x0;
        logic [9:0] e_x1;
        logic [9:0] e_y0;
        logic [9:0] e_y1;
        logic signed [31:0] e_u0sq;
        logic signed [31:0] e_ds0;
        logic signed [31:0] e_dds;
        logic signed [31:0] e_v0sq;
        logic signed [31:0] e_dv0;
        logic signed [31:0] e_ddv;
    } ellipse_setup_t;
    ellipse_setup_t ellipses [0:2];
    typedef struct packed {
        logic [9:0] q_x0;
        logic [9:0] q_x1;
        logic [9:0] q_y0;
        logic [9:0] q_y1;
        logic signed [31:0] q_t0;
        logic signed [31:0] q_d0;
        logic signed [31:0] q_mtx;
        logic signed [31:0] q_mty;
        logic signed [31:0] q_mdx;
        logic signed [31:0] q_mdy;
    } pin_setup_t;
    pin_setup_t pin_shapes [0:9];

    logic signed [31:0] key [0:13];
    logic [3:0] rank [0:13];
    logic [1:0] ofog [0:13];

    typedef enum logic [6:0] {
        F_IDLE, F_DW, F_SW,
        F_PJ0, F_PJ1, F_PJ2,
        F_EL0, F_EL1, F_EL2, F_EL3, F_EL4, F_EL5, F_EL6, F_EL7, F_EL8, F_EL9, F_EL10,
        F_B0, F_BOFF, F_B1, F_B2, F_B3,
        F_PSTART, F_P0, F_P1, F_P2, F_P3, F_P4, F_P5, F_P6, F_P7, F_P8, F_P9, F_P10, F_P11,
        F_P12, F_P13, F_P14, F_P15, F_P16, F_P17, F_P18, F_P19, F_P20, F_PNEXT, F_R0, F_R1, F_G0, F_G1, F_G2, F_G3, F_G4, F_G5,
        F_W0, F_W1, F_W2, F_W3, F_K0, F_K1, F_K2, F_U3,
        F_RQ
    } fst_t;
    fst_t fst, dv_ret, sw_ret, pj_ret, el_ret;

    logic signed [43:0] div_n;
    logic [31:0] div_d;
    logic div_go, div_done;
    logic signed [43:0] div_q;
    seq_div #(.NW(44), .DW(32)) fdiv (.clk, .start(div_go), .n(div_n), .d(div_d), .done(div_done), .q(div_q));
    logic sq_go, sq_done;
    logic [31:0] sq_v;
    logic [15:0] sq_root;
    seq_isqrt fsqrt (.clk, .start(sq_go), .v(sq_v), .done(sq_done), .root(sq_root));
    logic signed [24:0] ma;
    logic signed [17:0] mb;
    wire signed [42:0] mp = ma * mb;

    logic signed [31:0] pj_x, pj_y, pj_z, pj_d, pj_sx, pj_sy;
    logic pj_ok;

    logic signed [31:0] el_cx, el_cy, el_rx, el_ry, el_du, el_dv, el_u0, el_v0;
    logic signed [42:0] el_t;
    logic [9:0] el_x0, el_x1, el_y0, el_y1;
    logic [1:0] el_idx;
    logic el_en;

    logic signed [31:0] b_wx, b_wy, b_wz, b_cx, b_cy, b_r;
    logic [2:0] bk;
    logic b_vis;

    logic [3:0] pi;
    logic signed [31:0] p_x, p_y, p_zb, p_ls, p_zh, p_dxh, p_dyh, p_db, p_bsx, p_bsy, p_hsx, p_hsy;
    logic signed [31:0] p_ax, p_ay, p_g, p_e, p_q, p_w, p_mtx, p_mty, p_mdx, p_mdy;
    logic [31:0] p_a2;
    logic [15:0] p_alen;
    logic signed [42:0] p_acc;
    logic [15:0] p_s, p_c;
    logic [9:0] p_x0, p_x1, p_y0, p_y1;

    logic [3:0] ri, rj, rcnt;

    logic [9:0] g_x0, g_x1, g_y0, g_y1, g_bx0, g_by0;
    logic signed [31:0] g_t0, g_d0, g_step, g_sx, g_sy, g_h, g_ox, g_oy;
    logic [2:0] g_pose, g_pose_n;
    logic g_vis;
    logic signed [31:0] g_wy;

    logic wk;
    logic [9:0] w_x0 [0:1], w_x1 [0:1], w_y0 [0:1], w_y1 [0:1];
    logic [2:0] w_sh [0:1];
    logic signed [31:0] w_sx, w_sy, w_hw;
    logic signed [31:0] u_r;
    logic signed [15:0] u_cos;
    logic x_coin;

    function automatic logic signed [31:0] sat20(input logic signed [43:0] v);
        return v > 44'sd1048575 ? 32'sd1048575 : v < -44'sd1048575 ? -32'sd1048575 : 32'(v);
    endfunction
    function automatic logic signed [31:0] sat16(input logic signed [31:0] v);
        return v > 32'sd32767 ? 32'sd32767 : v < -32'sd32767 ? -32'sd32767 : v;
    endfunction
    function automatic logic [9:0] clampx(input logic signed [31:0] v, input logic [9:0] hi);
        return v < 0 ? 10'd0 : v > $signed({22'd0, hi}) ? hi : 10'(v);
    endfunction
    function automatic logic [1:0] fog_of(input logic signed [31:0] d);
        return 2'(d >= 32'sd19660800) + 2'(d >= 32'sd31457280) + 2'(d >= 32'sd45875200);
    endfunction

    always_comb begin
        logic signed [31:0] fall;
        b_vis = 0; b_wx = 0; b_wy = 0; b_wz = 32'sd278528;
        fall = 32'($unsigned(s_anim) * $unsigned(s_anim)) * 32'sd22938;
        if (s_stage == SETUP || s_stage == THINK || s_stage == MENU || s_stage == DROP) begin
            b_vis = 1;
            b_wx = s_bowler + 32'sd262144;
            b_wy = s_sw == 2 ? -32'sd1310720 : -32'sd2621440;
            b_wz = s_sw == 2 ? 32'sd786432 : s_sw == 1 ? 32'sd1572864 : 32'sd1966080;
            if (s_stage == DROP)
                b_wz = 32'sd1966080 - fall < 32'sd278528 ? 32'sd278528 : 32'sd1966080 - fall;
        end else if ((s_stage == ROLL || s_stage == REPLAY || s_stage == RESULT) && s_bact) begin
            b_vis = 1;
            b_wx = s_bx; b_wy = s_by;
            b_wz = (s_gut ? 32'sd163840 : s_big ? 32'(BALL_RQ_BIG) : 32'sd278528) + 32'(s_bz);
        end
    end

    logic [5:0] pose_age;
    logic [1:0] previous_sw;
    always_ff @(posedge clk) begin
        if(rst) begin pose_age<=0;previous_sw<=0;end
        else if(frame_ce) begin
            previous_sw<=sw_state;
            if(sw_state!=previous_sw) pose_age<=0;
            else if(pose_age!=63) pose_age<=pose_age+1'b1;
        end
    end

    always_comb begin
        g_vis = 1; g_pose_n = 0; g_wy = -32'sd3145728;
        if (s_stage == SETUP || s_stage == THINK || s_stage == DROP) begin
            g_pose_n = s_sw == 2 ? 3'd4 : s_sw == 1 ? (pose_age<6 ? 3'd1:pose_age<12 ? 3'd2:3'd3):3'd0;
            g_wy = s_sw == 2 ? -32'sd1966080 : s_sw == 1 ? -32'sd3014656 : -32'sd3145728;
        end else if (s_stage == ROLL || s_stage == RESULT) begin
            g_pose_n = s_anim<6 ? 3'd5:s_anim<24 ? 3'd6:3'd7; g_wy = -32'sd917504;
        end else g_vis = 0;
    end

    always_comb begin
        ma = 0; mb = 0;
        case (fst)
            F_EL3:  begin ma = 25'((32'(el_x0) <<< 4) - el_cx); mb = 18'(el_du); end
            F_EL4:  begin ma = 25'((32'(el_y0) <<< 4) - el_cy); mb = 18'(el_dv); end
            F_EL5:  begin ma = 25'(el_u0); mb = 18'(el_u0); end
            F_EL6:  begin ma = 25'(el_u0); mb = 18'(el_du); end
            F_EL7:  begin ma = 25'(el_du); mb = 18'(el_du); end
            F_EL8:  begin ma = 25'(el_v0); mb = 18'(el_v0); end
            F_EL9:  begin ma = 25'(el_v0); mb = 18'(el_dv); end
            F_EL10: begin ma = 25'(el_dv); mb = 18'(el_dv); end
            F_P1:   begin ma = 25'sd157286; mb = 18'(p_s); end
            F_P2:   begin ma = 25'sd983040; mb = 18'(p_s); end
            F_P3:   begin ma = 25'sd983040; mb = 18'(p_c); end
            F_P4:   begin ma = 25'(p_ls); mb = 18'(s_ux[pi]); end
            F_P5:   begin ma = 25'(p_ls); mb = 18'(s_uy[pi]); end
            F_P8:   begin ma = 25'(p_ax); mb = 18'(p_ax); end
            F_P9:   begin ma = 25'(p_ay); mb = 18'(p_ay); end
            F_P12:  begin ma = 25'(p_g); mb = 18'(p_ax); end
            F_P13:  begin ma = 25'(p_g); mb = 18'(p_ay); end
            F_P15:  begin ma = 25'(p_q); mb = 18'(p_ay); end
            F_P16:  begin ma = 25'(p_q); mb = 18'(p_ax); end
            F_P17:  begin ma = 25'(p_mtx); mb = 18'((32'(p_x0) <<< 4) - p_bsx); end
            F_P18:  begin ma = 25'(p_mty); mb = 18'((32'(p_y0) <<< 4) - p_bsy); end
            F_P19:  begin ma = 25'(p_mdx); mb = 18'((32'(p_x0) <<< 4) - p_bsx); end
            F_P20:  begin ma = 25'(p_mdy); mb = 18'((32'(p_y0) <<< 4) - p_bsy); end
            F_G4:   begin ma = 25'(g_step); mb = 18'(g_oy); end
            F_U3:   begin ma = 25'(u_r); mb = 18'(u_cos < 0 ? -u_cos : u_cos); end
            F_G5:   begin ma = 25'(g_step); mb = 18'(g_ox); end
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        div_go <= 0; sq_go <= 0;
        if (rst) begin
            fst <= F_IDLE;
            for (int i = 0; i < 3; i++) begin ellipses[i].e_x0 <= 10'd1023; ellipses[i].e_y0 <= 10'd1023; ellipses[i].e_x1 <= 0; ellipses[i].e_y1 <= 0; end
            for (int i = 0; i < 10; i++) begin pin_shapes[i].q_x0 <= 10'd1023; pin_shapes[i].q_y0 <= 10'd1023; pin_shapes[i].q_x1 <= 0; pin_shapes[i].q_y1 <= 0; end
            for (int i = 0; i <= 13; i++) begin rank[i] <= 4'(i); key[i] <= KEY_MAX; ofog[i] <= 0; end
            for (int k = 0; k < 2; k++) begin w_x0[k] <= 10'd1023; w_y0[k] <= 10'd1023; w_x1[k] <= 0; w_y1[k] <= 0; end
            x_coin <= 0;
            g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0;
        end else begin
            case (fst)
            F_IDLE: if (setup_go) fst <= F_B0;
            F_DW:   if (div_done) fst <= dv_ret;
            F_SW:   if (sq_done) fst <= sw_ret;

            F_PJ0, F_PJ1, F_PJ2: begin
                logic signed [31:0] depth;
                logic signed [43:0] source_coordinate, screen_origin;
                depth = pj_y - s_camy;
                source_coordinate = fst == F_PJ0 ? 44'(pj_x) : 44'(s_h16 - pj_z);
                screen_origin = fst == F_PJ1 ? 44'(CX16) : 44'(HZ16);
                if (fst == F_PJ0) pj_d <= depth;
                if (fst == F_PJ1) pj_sx <= sat20(screen_origin + div_q);
                if (fst == F_PJ2) pj_sy <= sat20(screen_origin + div_q);

                if (fst == F_PJ2) fst <= pj_ret;
                else if (fst == F_PJ0 && depth < D_MIN) begin
                    pj_ok <= 0;
                    fst <= pj_ret;
                end else begin
                    if (fst == F_PJ0) pj_ok <= 1;
                    div_n <= source_coordinate <<< 14;
                    div_d <= fst == F_PJ0 ? 32'(depth) : 32'(pj_d);
                    div_go <= 1;
                    dv_ret <= fst == F_PJ0 ? F_PJ1 : F_PJ2;
                    fst <= F_DW;
                end
            end

            F_EL0: begin
                logic signed [31:0] rx, ry, xa, xb, ya, yb;
                rx = el_rx < 16 ? 32'sd16 : el_rx > 16368 ? 32'sd16368 : el_rx;
                ry = el_ry < 16 ? 32'sd16 : el_ry > 16368 ? 32'sd16368 : el_ry;
                xa = (el_cx - rx) >>> 4; xb = (el_cx + rx + 15) >>> 4;
                ya = (el_cy - ry) >>> 4; yb = (el_cy + ry + 15) >>> 4;
                el_rx <= rx; el_ry <= ry;
                if (!el_en || xb < 0 || xa > 639 || yb < 0 || ya > 479) begin
                    ellipses[el_idx].e_x0 <= 10'd1023; ellipses[el_idx].e_y0 <= 10'd1023; ellipses[el_idx].e_x1 <= 0; ellipses[el_idx].e_y1 <= 0;
                    fst <= el_ret;
                end else begin
                    el_x0 <= clampx(xa, 10'd639); el_x1 <= clampx(xb, 10'd639);
                    el_y0 <= clampx(ya, 10'd479); el_y1 <= clampx(yb, 10'd479);
                    div_n <= 44'sd1048576; div_d <= 32'(rx); div_go <= 1; dv_ret <= F_EL1; fst <= F_DW;
                end
            end
            F_EL1: begin
                el_du <= 32'(div_q);
                div_n <= 44'sd1048576; div_d <= 32'(el_ry); div_go <= 1; dv_ret <= F_EL2; fst <= F_DW;
            end
            F_EL2: begin el_dv <= 32'(div_q); fst <= F_EL3; end
            F_EL3: begin el_u0 <= 32'(mp >>> 4); fst <= F_EL4; end
            F_EL4: begin el_v0 <= 32'(mp >>> 4); fst <= F_EL5; end
            F_EL5, F_EL8: begin
                if (fst == F_EL5) ellipses[el_idx].e_u0sq <= 32'(mp >>> 8);
                else ellipses[el_idx].e_v0sq <= 32'(mp >>> 8);
                fst <= fst == F_EL5 ? F_EL6 : F_EL9;
            end
            F_EL6, F_EL9: begin
                el_t <= mp;
                fst <= fst == F_EL6 ? F_EL7 : F_EL10;
            end
            F_EL7, F_EL10: begin
                logic signed [31:0] first_difference, second_difference;
                first_difference = 32'(((el_t <<< 1) + mp) >>> 8);
                second_difference = 32'((mp <<< 1) >>> 8);
                if (fst == F_EL7) begin
                    ellipses[el_idx].e_ds0 <= first_difference;
                    ellipses[el_idx].e_dds <= second_difference;
                    fst <= F_EL8;
                end else begin
                    ellipses[el_idx].e_dv0 <= first_difference;
                    ellipses[el_idx].e_ddv <= second_difference;
                    ellipses[el_idx].e_x0 <= el_x0;
                    ellipses[el_idx].e_x1 <= el_x1;
                    ellipses[el_idx].e_y0 <= el_y0;
                    ellipses[el_idx].e_y1 <= el_y1;
                    fst <= el_ret;
                end
            end

            F_B0: begin
                if (!b_vis) begin bk <= 0; key[10] <= KEY_MAX; fst <= F_BOFF; end
                else begin pj_x <= b_wx; pj_y <= b_wy; pj_z <= b_wz; pj_ret <= F_B1; fst <= F_PJ0; end
            end
            F_BOFF: begin
                el_en <= 0; el_idx <= 2'(bk); bk <= bk + 1'b1;
                el_ret <= bk == 3'd1 ? F_PSTART : F_BOFF; fst <= F_EL0;
            end
            F_B1: begin
                if (!pj_ok) begin bk <= 0; key[10] <= KEY_MAX; fst <= F_BOFF; end
                else begin
                    b_cx <= pj_sx; b_cy <= pj_sy; key[10] <= pj_d; ofog[10] <= fog_of(pj_d);
                    div_n <= (s_big ? 44'(BALL_RQ_BIG) : 44'sd278528) <<< 14; div_d <= 32'(pj_d); div_go <= 1; dv_ret <= F_B2; fst <= F_DW;
                end
            end
            F_B2: begin
                logic signed [31:0] r;
                r = div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q);
                b_r <= r;
                el_cx <= b_cx; el_cy <= b_cy; el_rx <= r; el_ry <= r; el_idx <= 0; el_en <= 1;
                el_ret <= F_B3; fst <= F_EL0;
            end
            F_B3: begin
                el_cx <= b_cx - ((b_r >>> 2) + (b_r >>> 4) + (b_r >>> 5));
                el_cy <= b_cy - ((b_r >>> 2) + (b_r >>> 3) + (b_r >>> 5));
                el_rx <= b_r >>> 1; el_ry <= b_r >>> 1; el_idx <= 1; el_en <= 1;
                el_ret <= F_PSTART; fst <= F_EL0;
            end

            F_PSTART: begin pi <= 0; fst <= F_P0; end
            F_P0: begin
                if (pi == 4'd10) begin fst <= F_W0; wk <= 1'b0; end
                else begin
                    logic [11:0] tv;
                    p_x <= s_px[pi]; p_y <= s_py[pi];
                    tv = s_pt[pi];
                    if (s_ps[pi] == PS_WOBBLE) tv = 12'(fcnt[3] ? 4'd15 - fcnt[3:0] : fcnt[3:0]) * 12'd10;
                    p_s <= TSIN[tv[9:4]]; p_c <= TSIN[6'd63 - tv[9:4]];
                    if (s_ps[pi] == PS_OFF) begin
                        pin_shapes[pi].q_x0 <= 10'd1023; pin_shapes[pi].q_y0 <= 10'd1023; pin_shapes[pi].q_x1 <= 0; pin_shapes[pi].q_y1 <= 0;
                        key[pi] <= KEY_MAX;
                        fst <= F_PNEXT;
                    end else fst <= F_P1;
                end
            end
            F_P1: begin p_zb <= 32'(mp >>> 14); fst <= F_P2; end
            F_P2: begin p_ls <= 32'(mp >>> 14); fst <= F_P3; end
            F_P3: begin p_zh <= p_zb + 32'(mp >>> 14); fst <= F_P4; end
            F_P4: begin p_dxh <= 32'(mp >>> 14); fst <= F_P5; end
            F_P5: begin
                p_dyh <= 32'(mp >>> 14);
                pj_x <= p_x; pj_y <= p_y; pj_z <= p_zb; pj_ret <= F_P6; fst <= F_PJ0;
            end
            F_P6: begin
                if (!pj_ok) begin
                    pin_shapes[pi].q_x0 <= 10'd1023; pin_shapes[pi].q_y0 <= 10'd1023; pin_shapes[pi].q_x1 <= 0; pin_shapes[pi].q_y1 <= 0; key[pi] <= KEY_MAX;
                    fst <= F_PNEXT;
                end else begin
                    p_db <= pj_d; p_bsx <= pj_sx; p_bsy <= pj_sy;
                    pj_x <= p_x + p_dxh; pj_y <= p_y + p_dyh; pj_z <= p_zh; pj_ret <= F_P7; fst <= F_PJ0;
                end
            end
            F_P7: begin
                if (!pj_ok) begin
                    pin_shapes[pi].q_x0 <= 10'd1023; pin_shapes[pi].q_y0 <= 10'd1023; pin_shapes[pi].q_x1 <= 0; pin_shapes[pi].q_y1 <= 0; key[pi] <= KEY_MAX;
                    fst <= F_PNEXT;
                end else begin
                    p_hsx <= pj_sx; p_hsy <= pj_sy;
                    p_ax <= sat16(pj_sx - p_bsx); p_ay <= sat16(pj_sy - p_bsy);
                    fst <= F_P8;
                end
            end
            F_P8: begin p_a2 <= 32'(mp); fst <= F_P9; end
            F_P9: begin
                logic [31:0] a2;
                a2 = p_a2 + 32'(mp);
                if (a2 < 32'd4096) begin p_ax <= 0; p_ay <= -32'sd64; p_a2 <= 32'd4096; end
                else p_a2 <= a2;
                fst <= F_P10;
            end
            F_P10: begin div_n <= 44'sd983040 <<< 16; div_d <= p_a2; div_go <= 1; dv_ret <= F_P11; fst <= F_DW; end
            F_P11: begin
                p_g <= div_q > 44'sd16777215 ? 32'sd16777215 : 32'(div_q);
                sq_v <= p_a2; sq_go <= 1; sw_ret <= F_P12; fst <= F_SW;
            end
            F_P12: begin
                p_alen <= sq_root; p_mtx <= 32'(mp >>> 12);
                fst <= F_P13;
            end
            F_P13: begin
                p_mty <= 32'(mp >>> 12);
                p_e <= p_db >>> 10;
                div_n <= 44'(p_db >>> 10) <<< 12; div_d <= {16'd0, p_alen}; div_go <= 1; dv_ret <= F_P14; fst <= F_DW;
            end
            F_P14: begin
                p_q <= div_q > 44'sd16777215 ? 32'sd16777215 : 32'(div_q);
                div_n <= 44'sd163840 <<< 4; div_d <= 32'(p_e); div_go <= 1; dv_ret <= F_P15; fst <= F_DW;
            end
            F_P15: begin
                p_w <= div_q > 44'sd32767 ? 32'sd32767 : 32'(div_q);
                p_mdx <= -32'(mp >>> 12);
                fst <= F_P16;
            end
            F_P16: begin
                logic signed [31:0] lx, hx, ly, hy, xa, xb, ya, yb;
                p_mdy <= 32'(mp >>> 12);
                lx = (p_bsx < p_hsx ? p_bsx : p_hsx) - p_w; hx = (p_bsx < p_hsx ? p_hsx : p_bsx) + p_w;
                ly = (p_bsy < p_hsy ? p_bsy : p_hsy) - p_w; hy = (p_bsy < p_hsy ? p_hsy : p_bsy) + p_w;
                xa = lx >>> 4; xb = (hx + 15) >>> 4; ya = ly >>> 4; yb = (hy + 15) >>> 4;
                if (xb < 0 || xa > 639 || yb < 0 || ya > 479) begin
                    pin_shapes[pi].q_x0 <= 10'd1023; pin_shapes[pi].q_y0 <= 10'd1023; pin_shapes[pi].q_x1 <= 0; pin_shapes[pi].q_y1 <= 0; key[pi] <= KEY_MAX;
                    fst <= F_PNEXT;
                end else begin
                    p_x0 <= clampx(xa, 10'd639); p_x1 <= clampx(xb, 10'd639);
                    p_y0 <= clampx(ya, 10'd479); p_y1 <= clampx(yb, 10'd479);
                    fst <= F_P17;
                end
            end
            F_P17: begin p_acc <= mp; fst <= F_P18; end
            F_P18: begin pin_shapes[pi].q_t0 <= 32'((p_acc + mp) >>> 4); fst <= F_P19; end
            F_P19: begin p_acc <= mp; fst <= F_P20; end
            F_P20: begin
                pin_shapes[pi].q_d0 <= 32'((p_acc + mp) >>> 4);
                pin_shapes[pi].q_mtx <= p_mtx; pin_shapes[pi].q_mty <= p_mty; pin_shapes[pi].q_mdx <= p_mdx; pin_shapes[pi].q_mdy <= p_mdy;
                pin_shapes[pi].q_x0 <= p_x0; pin_shapes[pi].q_x1 <= p_x1; pin_shapes[pi].q_y0 <= p_y0; pin_shapes[pi].q_y1 <= p_y1;
                key[pi] <= p_db; ofog[pi] <= fog_of(p_db);
                fst <= F_PNEXT;
            end
            F_PNEXT: begin pi <= pi + 1'b1; fst <= F_P0; end

            F_W0: begin
                if (!s_chaos || s_w[wk].y == 0) begin
                    w_x0[wk] <= 10'd1023; w_y0[wk] <= 10'd1023; w_x1[wk] <= 0; w_y1[wk] <= 0;
                    key[4'd11 + 4'(wk)] <= KEY_MAX; fst <= wk ? F_K0 : F_W0; wk <= 1'b1;
                end else begin
                    pj_x <= s_wx[wk]; pj_y <= 32'(s_w[wk].y) <<< 20; pj_z <= 0; pj_ret <= F_W1; fst <= F_PJ0;
                end
            end
            F_W1: begin
                if (!pj_ok) begin
                    w_x0[wk] <= 10'd1023; w_y0[wk] <= 10'd1023; w_x1[wk] <= 0; w_y1[wk] <= 0;
                    key[4'd11 + 4'(wk)] <= KEY_MAX; fst <= wk ? F_K0 : F_W0; wk <= 1'b1;
                end else begin
                    w_sx <= pj_sx; w_sy <= pj_sy;
                    key[4'd11 + 4'(wk)] <= pj_d; ofog[4'd11 + 4'(wk)] <= fog_of(pj_d);
                    div_n <= 44'(32'(s_w[wk].hw) <<< 16) <<< 14; div_d <= 32'(pj_d); div_go <= 1; dv_ret <= F_W2; fst <= F_DW;
                end
            end
            F_W2: begin
                w_hw <= div_q > 44'sd32767 ? 32'sd32767 : 32'(div_q);
                div_n <= (s_w[wk].tall ? 44'(WALL_TALL) : 44'(WALL_LOW)) <<< 14; div_d <= 32'(pj_d); div_go <= 1;
                dv_ret <= F_W3; fst <= F_DW;
            end
            F_W3: begin
                logic signed [31:0] h, xa, xb, ya, yb;
                h = div_q > 44'sd32767 ? 32'sd32767 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q);
                xa = (w_sx - w_hw) >>> 4; xb = (w_sx + w_hw + 15) >>> 4;
                ya = (w_sy - h) >>> 4;    yb = (w_sy + 15) >>> 4;
                if (xb < 0 || xa > 639 || yb < 0 || ya > 479) begin
                    w_x0[wk] <= 10'd1023; w_y0[wk] <= 10'd1023; w_x1[wk] <= 0; w_y1[wk] <= 0;
                end else begin
                    w_x0[wk] <= clampx(xa, 10'd639); w_x1[wk] <= clampx(xb, 10'd639);
                    w_y0[wk] <= clampx(ya, 10'd479); w_y1[wk] <= clampx(yb, 10'd479);
                end

                w_sh[wk] <= h >= 32'sd2048 ? 3'd5 : h >= 32'sd1024 ? 3'd4 : h >= 32'sd512 ? 3'd3 : h >= 32'sd256 ? 3'd2 : 3'd1;
                fst <= wk ? F_K0 : F_W0; wk <= 1'b1;
            end

            F_K0: begin
                u_cos <= SIN64[6'(fcnt[5:0] + 6'd16)];
                if (s_chaos && s_pk != 0 && !s_picked) begin
                    x_coin <= 1; pj_x <= 32'(s_pkx) <<< 17; pj_y <= 32'(s_pky) <<< 20;
                    pj_z <= 32'sd786432 + (32'(SIN64[fcnt[7:2]]) <<< 3);
                    pj_ret <= F_K1; fst <= F_PJ0;
                end else begin key[13] <= KEY_MAX; el_en <= 0; el_idx <= 2'd2; el_ret <= F_RQ; fst <= F_EL0; end
            end
            F_K1: begin
                if (!pj_ok) begin key[13] <= KEY_MAX; el_en <= 0; el_idx <= 2'd2; el_ret <= F_RQ; fst <= F_EL0; end
                else begin
                    key[13] <= pj_d; ofog[13] <= fog_of(pj_d); el_cx <= pj_sx; el_cy <= pj_sy;
                    div_n <= (x_coin ? 44'sd393216 : 44'sd278528) <<< 14; div_d <= 32'(pj_d); div_go <= 1;
                    dv_ret <= F_K2; fst <= F_DW;
                end
            end
            F_K2: begin
                logic signed [31:0] r;
                r = div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd32 ? 32'sd32 : 32'(div_q);
                u_r <= r; el_ry <= r; el_rx <= r;
                if (x_coin) fst <= F_U3;
                else begin el_en <= 1; el_idx <= 2'd2; el_ret <= F_RQ; fst <= F_EL0; end
            end
            F_U3: begin el_rx <= 32'(mp >>> 14); el_en <= 1; el_idx <= 2'd2; el_ret <= F_RQ; fst <= F_EL0; end
            F_RQ: begin ri <= 0; rj <= 0; rcnt <= 0; fst <= F_R0; end

            F_R0: fst <= F_R1;
            F_R1: begin
                logic [3:0] c;
                c = rcnt + (($signed({key[rj], rj}) < $signed({key[ri], ri})) ? 4'd1 : 4'd0);
                if (rj == 4'd13) begin
                    rank[ri] <= c; rcnt <= 0; rj <= 0;
                    if (ri == 4'd13) fst <= F_G0; else ri <= ri + 1'b1;
                end else begin rcnt <= c; rj <= rj + 1'b1; end
            end

            F_G0: begin
                if (!g_vis) begin g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0; fst <= F_IDLE; end
                else if (s_stage == SETUP && g_wy - s_camy < 32'sd6291456) begin

                    pj_x <= s_bowler; pj_y <= s_camy + 32'sd6291456; pj_z <= -32'sd1966080;
                    pj_ret <= F_G1; fst <= F_PJ0;
                end else begin pj_x <= s_bowler; pj_y <= g_wy; pj_z <= 0; pj_ret <= F_G1; fst <= F_PJ0; end
            end
            F_G1: begin
                if (!pj_ok || pj_d < 32'sd2621440) begin
                    g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0; fst <= F_IDLE;
                end else begin
                    g_sx <= pj_sx; g_sy <= pj_sy;
                    div_n <= 44'sd3145728 <<< 14; div_d <= 32'(pj_d);
                    div_go <= 1; dv_ret <= F_G2; fst <= F_DW;
                end
            end
            F_G2: begin
                logic signed [31:0] h;
                h = div_q > 44'sd65535 ? 32'sd65535 : div_q < 44'sd256 ? 32'sd256 : 32'(div_q);
                g_h <= h;
                div_n <= 44'sd134217728; div_d <= 32'(h);
                div_go <= 1; dv_ret <= F_G3; fst <= F_DW;
            end
            F_G3: begin
                logic signed [31:0] xa, xb, ya, yb, top, left;
                g_step <= 32'(div_q);
                top = g_sy - g_h; left = g_sx - (g_h >>> 2);
                xa = left >>> 4; xb = (g_sx + (g_h >>> 2) + 15) >>> 4;
                ya = top >>> 4;  yb = (g_sy + 15) >>> 4;
                if (xb < 0 || xa > 639 || yb < 0 || ya > 479) begin
                    g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0; fst <= F_IDLE;
                end else begin
                    g_bx0 <= clampx(xa, 10'd639); g_x1 <= clampx(xb, 10'd639);
                    g_by0 <= clampx(ya, 10'd479); g_y1 <= clampx(yb, 10'd479);
                    g_ox <= (32'(clampx(xa, 10'd639)) <<< 4) - left;
                    g_oy <= (32'(clampx(ya, 10'd479)) <<< 4) - top;
                    fst <= F_G4;
                end
            end
            F_G4: begin g_t0 <= 32'(mp >>> 4); fst <= F_G5; end
            F_G5: begin
                g_d0 <= 32'(mp >>> 4);
                g_x0 <= g_bx0; g_y0 <= g_by0; g_pose <= g_pose_n;
                fst <= F_IDLE;
            end
            default: fst <= F_IDLE;
            endcase
        end
    end

    localparam logic [1:0] RM_FLOOR = 0, RM_PIT = 1, RM_WALL = 2;
    logic [3:0] rs;
    logic signed [11:0] syr;
    logic signed [43:0] rdiv_n;
    logic [31:0] rdiv_d;
    logic rdiv_go, rdiv_done;
    logic signed [43:0] rdiv_q;
    seq_div #(.NW(44), .DW(32)) rdiv (.clk, .start(rdiv_go), .n(rdiv_n), .d(rdiv_d), .done(rdiv_done), .q(rdiv_q));
    logic signed [24:0] ra;
    logic signed [17:0] rb;
    wire signed [42:0] rp = ra * rb;
    logic signed [43:0] n_dq;
    logic signed [31:0] n_dsel, n_du, n_u0, n_y, n_zw, n_xc;
    logic n_bnc;
    wire s_bank = s_chaos && s_pk == 3'(PK_RAILS) && !s_narrow;
    logic [1:0] n_mode;
    typedef struct packed {
        logic [1:0] mode, fog, zone;
        logic signed [31:0] du, u0, y, zrel, ua;
        logic seam, foul, appr, deck, gloss, dots, aim, aimb, stripe;
        logic [2:0] hz;
        logic [3:0][15:0] arrow_width;
    } scanline_t;
    scanline_t visible_row, next_row;

    wire signed [31:0] d_deck = 32'(DECK_END) - s_camy;
    wire signed [31:0] d_back = BACK_Y - s_camy;
    wire signed [17:0] tan_a = 18'(s_aim) * 18'sd137;
    localparam logic signed [31:0] ARROW_TIP [0:3] = '{32'sd12189696, 32'sd11730944, 32'sd11272192, 32'sd10813440};

    always_comb begin
        ra = 0; rb = 0;
        case (rs)
            4'd3: begin ra = 25'(n_dsel >>> 8); rb = 18'sd61588; end
            4'd4: begin ra = 25'(syr); rb = 18'(d_back >>> 14); end
            4'd5: begin ra = 25'(n_y > 32'sd16777215 ? 32'sd16777215 : n_y < 0 ? 32'sd0 : n_y); rb = tan_a; end
            4'd6: begin ra = 25'(n_xc); rb = 18'sd61588; end
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        rdiv_go <= 0;
        if (rst) rs <= 0;
        else case (rs)
            4'd0: if (draw_x == 10'd0) begin
                syr <= $signed({2'b0, ny}) - 12'(HZ);
                if ($signed({2'b0, ny}) - 12'(HZ) > 0) begin
                    rdiv_n <= 44'(s_h16) <<< 10; rdiv_d <= 32'($signed({2'b0, ny}) - 12'(HZ)); rdiv_go <= 1; rs <= 4'd1;
                end else begin n_dq <= 44'sh7FF_FFFF_FFFF; rs <= 4'd2; end
            end
            4'd1: if (rdiv_done) begin n_dq <= rdiv_q; rs <= 4'd2; end
            4'd2: begin
                if (syr > 0 && n_dq <= 44'(d_deck)) begin n_mode <= RM_FLOOR; n_dsel <= 32'(n_dq); end
                else if (syr > 0 && n_dq <= 44'(d_back)) begin n_mode <= RM_PIT; n_dsel <= 32'(n_dq); end
                else begin n_mode <= RM_WALL; n_dsel <= d_back; end
                rs <= 4'd3;
            end
            4'd3: begin
                logic signed [31:0] du;
                du = 32'(rp >>> 18);
                n_du <= du;
                n_u0 <= U_MID - (du <<< 8) - (du <<< 6);
                n_y <= s_camy + n_dsel;
                rs <= 4'd4;
            end
            4'd4: begin
                n_zw <= s_h16 - 32'(rp >>> 4);
                rs <= 4'd5;
            end
            4'd5: begin

                logic signed [31:0] xc;
                logic b;
                xc = s_bowler + 32'(rp >>> 16); b = 0;
                if (s_bank) begin
                    for (int k = 0; k < 2; k++) begin
                        if (xc > 32'(RAIL_X)) begin xc = 32'(RAIL_X) * 2 - xc; b = 1; end
                        else if (xc < -32'(RAIL_X)) begin xc = -32'(RAIL_X) * 2 - xc; b = 1; end
                    end
                end
                n_xc <= xc; n_bnc <= b; rs <= 4'd6;
            end
            4'd6: begin
                logic signed [31:0] y, zw;
                y = n_y; zw = n_zw;
                next_row.ua <= U_MID + 32'(rp >>> 16);
                next_row.mode <= n_mode;
                next_row.du <= n_du;
                next_row.u0 <= n_u0;
                next_row.y <= n_y;
                next_row.fog <= n_mode == RM_WALL ? 2'd3 : fog_of(n_dsel);
                next_row.seam <= n_du < 32'sd16384;
                next_row.foul <= y > -32'sd39322 && y < 32'sd39322;
                next_row.appr <= y <= -32'sd39322;
                next_row.deck <= y >= 32'(PIN_Y0) - 32'sd393216;
                next_row.gloss <= y > 0 && y < s_oil && y[22:16] < 7'd10;
                next_row.dots <= y > 32'sd5455872 && y < 32'sd5554176;
                next_row.hz <= 3'd0;
                if (y[31:26] == 0) begin
                    if (s_ta != 0 && y[25:20] >= s_a0 && y[25:20] < s_a1) next_row.hz <= s_ta;
                end
                next_row.aim <= s_aimshow && y > 32'sd393216 && y < (s_bank ? 32'sd35389440 : 32'sd11796480) && y[18];
                next_row.aimb <= n_bnc;
                for (int n = 0; n < 4; n++) begin
                    logic signed [31:0] rel;
                    rel = ARROW_TIP[n] - y;
                    next_row.arrow_width[n] <= rel >= 0 && rel < 32'sd458752 ? 16'((rel >>> 4) + (rel >>> 6)) : 16'd0;
                end
                next_row.zone <= zw < 0 ? 2'd0 : zw < 32'sd1310720 ? 2'd1 : zw < 32'sd3670016 ? 2'd2 : 2'd3;
                next_row.zrel <= zw - 32'sd1441792;
                next_row.stripe <= zw >= 32'sd2883584 && zw < 32'sd3080192;
                rs <= 4'd7;
            end
            4'd7: if (draw_x == 10'd799) begin
                visible_row <= next_row;
                rs <= 4'd0;
            end
            default: rs <= 0;
        endcase
    end

    logic signed [31:0] U;
    always_ff @(posedge clk) U <= draw_x == 10'd0 ? visible_row.u0 : U + visible_row.du;

    logic e_in [0:2];
    logic signed [31:0] e_s [0:2];
    logic q_in [0:9];
    logic signed [31:0] q_t [0:9], q_d [0:9];
    genvar gi;
    generate
        for (gi = 0; gi < 3; gi++) begin : g_ell
            ell_unit eu (.clk, .dx(draw_x), .dy(draw_y), .x0(ellipses[gi].e_x0), .x1(ellipses[gi].e_x1), .y0(ellipses[gi].e_y0),
                .y1(ellipses[gi].e_y1), .u0sq(ellipses[gi].e_u0sq), .ds0(ellipses[gi].e_ds0), .dds(ellipses[gi].e_dds), .v0sq(ellipses[gi].e_v0sq),
                .dv0(ellipses[gi].e_dv0), .ddv(ellipses[gi].e_ddv), .in(e_in[gi]), .s(e_s[gi]));
        end
        for (gi = 0; gi < 10; gi++) begin : g_pin
            pin_unit pu (.clk, .dx(draw_x), .dy(draw_y), .x0(pin_shapes[gi].q_x0), .x1(pin_shapes[gi].q_x1), .y0(pin_shapes[gi].q_y0),
                .y1(pin_shapes[gi].q_y1), .t0(pin_shapes[gi].q_t0), .d0(pin_shapes[gi].q_d0), .mtx(pin_shapes[gi].q_mtx), .mty(pin_shapes[gi].q_mty),
                .mdx(pin_shapes[gi].q_mdx), .mdy(pin_shapes[gi].q_mdy), .in(q_in[gi]), .t(q_t[gi]), .d(q_d[gi]));
        end
    endgenerate
    logic g_in;
    logic signed [31:0] g_t, g_d;
    pin_unit gu (.clk, .dx(draw_x), .dy(draw_y), .x0(g_x0), .x1(g_x1), .y0(g_y0), .y1(g_y1),
        .t0(g_t0), .d0(g_d0), .mtx(32'sd0), .mty(g_step), .mdx(g_step), .mdy(32'sd0),
        .in(g_in), .t(g_t), .d(g_d));

    logic w_in [0:1], w_top [0:1], w_edge [0:1], w_st [0:1];
    always_ff @(posedge clk) begin
        for (int k = 0; k < 2; k++) begin
            logic [10:0] sum;
            sum = 11'(draw_x - w_x0[k]) + 11'(draw_y - w_y0[k]);
            w_in[k] <= draw_x >= w_x0[k] && draw_x <= w_x1[k] && draw_y >= w_y0[k] && draw_y <= w_y1[k];
            w_top[k] <= draw_y <= w_y0[k] + 10'd1;
            w_edge[k] <= draw_x == w_x0[k] || draw_x == w_x1[k] || draw_y == w_y1[k];
            w_st[k] <= sum[w_sh[k]];
        end
    end
    (* rom_style = "block" *) logic [3:0] GHOST [0:65535];
    initial $readmemh("assets/bowler_sprite.mem", GHOST);
    logic [3:0] s2_ghost;
    logic s2_gin;
    always_ff @(posedge clk) begin
        s2_ghost <= GHOST[{g_pose, g_t[22:16], g_d[21:16]}];
        s2_gin <= g_in && g_t >= 0 && g_t < 32'sd8388608 && g_d >= 0 && g_d < 32'sd4194304;
    end

    function automatic logic [11:0] mix(input logic [11:0] c, input logic [11:0] h, input logic [1:0] l);
        logic [11:0] o;
        for (int k = 0; k < 3; k++) begin
            logic signed [5:0] a, b, dlt;
            a = $signed({2'b0, c[4*k +: 4]}); b = $signed({2'b0, h[4*k +: 4]});
            dlt = 6'((((b - a) * $signed({4'b0, l})) >>> 3));
            o[4*k +: 4] = 4'(a + dlt);
        end
        return o;
    endfunction

    function automatic logic [11:0] grain(input logic [11:0] c, input logic [3:0] t, input logic far);
        logic signed [5:0] d, v;
        d = far ? ($signed({2'b0, t}) - 6'sd8) >>> 2 : ($signed({2'b0, t}) - 6'sd8) >>> 1;
        for (int k = 0; k < 3; k++) begin
            v = $signed({2'b0, c[k*4 +: 4]}) + d;
            grain[k*4 +: 4] = v < 0 ? 4'd0 : v > 6'sd15 ? 4'd15 : v[3:0];
        end
    endfunction

    function automatic logic [11:0] dim(input logic [11:0] c, input logic [1:0] k);
        logic [11:0] o;
        for (int j = 0; j < 3; j++) begin
            logic [3:0] v;
            v = c[4*j +: 4];
            case (k)
                2'd0: o[4*j +: 4] = v;
                2'd1: o[4*j +: 4] = v - (v >> 2);
                2'd2: o[4*j +: 4] = v - (v >> 2) - (v >> 3);
                default: o[4*j +: 4] = v >> 1;
            endcase
        end
        return o;
    endfunction
    function automatic logic [11:0] brighten(input logic [11:0] c);
        logic [11:0] o;
        for (int j = 0; j < 3; j++) begin
            logic [4:0] expanded;
            expanded = {1'b0, c[4*j +: 4]} + 5'd2;
            o[4*j +: 4] = expanded[4] ? 4'hF : expanded[3:0];
        end
        return o;
    endfunction

    function automatic logic [2:0] arrow_n(input logic [5:0] b);
        logic [5:0] distance;
        distance = b >= 31 ? b - 6'd31 : 6'd31 - b;
        case (distance)
            0: return 3'd0;
            5: return 3'd1;
            10: return 3'd2;
            15: return 3'd3;
            default: return 3'd7;
        endcase
    endfunction
    function automatic logic dot_b(input logic [5:0] b);
        case (b)
            6'd14, 6'd16, 6'd19, 6'd22, 6'd25, 6'd38, 6'd41, 6'd44, 6'd47, 6'd49: return 1'b1;
            default: return 1'b0;
        endcase
    endfunction

    logic [11:0] s2_bg;
    logic s2_floor, s2_bsh1, s2_bsh2, s2_psh;

    (* rom_style = "block" *) logic [3:0] WOOD [0:16383];
    initial $readmemh("assets/wood_texture.mem", WOOD);
    logic [3:0] s2_wtex;
    logic s2_wood;
    always_ff @(posedge clk) s2_wtex <= WOOD[{8'(visible_row.y[24:17] + {U[21:18], 4'b0110}), U[17:12]}];
    logic s2_bcov;
    logic [2:0] s2_bcode;
    logic s2_wcov [0:1];
    logic [11:0] s2_wcol [0:1];
    logic s2_xcov, s2_xrim;
    logic s2_pcov [0:9], s2_pstr [0:9];
    logic [2:0] s2_pband [0:9];

    always_ff @(posedge clk) begin

        logic signed [9:0] lane_i;
        logic [21:0] ul;
        logic [5:0] bi;
        logic [15:0] bf, bfd;
        logic [11:0] c;
        logic other, wood;
        lane_i = 10'(U >>> 22);
        ul = U[21:0]; bi = U[21:16]; bf = U[15:0];
        bfd = bf[15] ? bf - 16'd32768 : 16'd32768 - bf;
        other = lane_i != 0;
        c = 12'h000;
        wood = 0;
        s2_floor <= visible_row.mode == RM_FLOOR;
        if (visible_row.mode == RM_FLOOR) begin
            logic [1:0] tone;
            tone = {bi[0] ^ bi[3] ^ lane_i[0], bi[1] ^ bi[4]};
            if (visible_row.appr) begin
                wood = 1;
                c = tone[0] ? 12'hB84 : 12'hC95;
                if (visible_row.seam && bf < visible_row.du[15:0]) c = 12'h853;
            end else if (ul >= 22'd786432 && ul < 22'd3342336) begin
                wood = 1;
                case (tone)
                    2'd0: c = 12'hEA6; 2'd1: c = 12'hD95; 2'd2: c = 12'hEB6; default: c = 12'hC95;
                endcase
                if (visible_row.deck) c = tone[0] ? 12'hFC8 : 12'hEB7;
                if (visible_row.seam && bf < visible_row.du[15:0]) c = 12'h963;
                begin
                    logic [2:0] an;
                    an = arrow_n(bi);
                    if (an != 3'd7 && bfd < visible_row.arrow_width[an[1:0]]) c = 12'h722;
                end
                if (visible_row.dots && dot_b(bi) && bfd < 16'd12000) c = 12'h632;
                if (visible_row.gloss && (ul > 22'd1409024 ? ul - 22'd1409024 : 22'd1409024 - ul) < 22'd655360 + 22'd65536)
                    c = brighten(c);
                if (visible_row.hz != 0 && !visible_row.deck && !other) begin
                    case (visible_row.hz)
                        3'(HZ_ICE): begin
                            c = tone[0] ? 12'hBDF : 12'hCEF;
                            if ((U[18:16] ^ visible_row.y[19:17] ^ fcnt[5:3]) == 3'd0 && bf < 16'h2800) c = 12'hFFF;
                        end
                        3'(HZ_PAD): begin
                            c = (visible_row.y[19:18] == fcnt[4:3]) ? 12'hFE5 : visible_row.y[18] ? 12'hF80 : 12'hD50;
                        end
                        default: ;
                    endcase
                end
                if (s_narrow && !other && !visible_row.deck) begin
                    logic [21:0] ad;
                    ad = ul > 22'd2064384 ? ul - 22'd2064384 : 22'd2064384 - ul;
                    if (ad >= 22'd615850) begin
                        wood = 0;
                        c = ad < 22'd714154 ? (s_rails ? (fcnt[4] ? 12'hDFF : 12'hAEF) : 12'h99A) :
                            ad < 22'd780000 ? (s_rails ? 12'h3BE : 12'h778) : 12'h445;
                    end
                end
                if (!other && visible_row.aim) begin
                    logic signed [31:0] da;
                    da = U - visible_row.ua;
                    if ((da < 0 ? -da : da) < (visible_row.du > 32'sd36000 ? visible_row.du : 32'sd36000)) c = visible_row.aimb ? 12'h5EF : 12'hFD2;
                end
            end else if (ul >= 22'd216924 && ul < 22'd3911762) begin
                logic [21:0] gd;
                gd = ul < 22'd786432 ? (ul > 22'd501678 ? ul - 22'd501678 : 22'd501678 - ul)
                                     : (ul > 22'd3627016 ? ul - 22'd3627016 : 22'd3627016 - ul);
                c = gd < 22'd131072 ? 12'h99A : gd < 22'd229376 ? 12'h778 : 12'h556;
                if (s_rails && !s_narrow && !other && !visible_row.deck)
                    c = gd < 22'd98304 ? (fcnt[4] ? 12'hDFF : 12'hAEF) : gd < 22'd196608 ? 12'h3BE : 12'h146;
                if (visible_row.deck) c = dim(c, 2'd1);
            end else begin
                c = (ul < 22'd216924 && ul > 22'd150000) || (ul >= 22'd3911762 && ul < 22'd3980000) ? 12'hBBB : 12'h532;
                if (visible_row.deck) c = 12'h321;
            end
            if (visible_row.foul) begin c = 12'h211; wood = 0; end
            if (other) c = dim(c, 2'd2);
        end else if (visible_row.mode == RM_PIT) begin
            c = 12'h111;
        end else begin
            case (visible_row.zone)
                2'd0: c = 12'h111;
                2'd1: c = 12'h001;
                2'd2: begin
                    if (ul >= 22'd216924 && ul < 22'd3911762) begin
                        logic signed [31:0] ax, v;
                        case (lane_i[1:0])
                            2'd0: c = 12'h24B; 2'd1: c = 12'h829; 2'd2: c = 12'h189; default: c = 12'hA32;
                        endcase
                        if (s_chaos) c = lane_i[0] ? 12'h1AA : 12'h62B;
                        ax = $signed({10'd0, ul > 22'd2064384 ? ul - 22'd2064384 : 22'd2064384 - ul});
                        v = visible_row.zrel - ((ax >>> 1) + (ax >>> 3));
                        if (v >= 0 && v < 32'sd196608) c = 12'hFFF;
                        else if (v >= 32'sd327680 && v < 32'sd524288) c = 12'hE22;
                        if (visible_row.stripe) c = s_chaos ? 12'h0FD : 12'hFC3;
                    end else c = 12'h112;
                end
                default: begin

                    logic [21:0] md;
                    md = ul > 22'd2064384 ? ul - 22'd2064384 : 22'd2064384 - ul;
                    c = visible_row.zrel[20] ? 12'h224 : 12'h113;
                    if (draw_y >= 10'd6 && draw_y < 10'd12) c = 12'hFEC;
                    else if (draw_y >= 10'd12 && draw_y < 10'd15) c = 12'h987;
                    else if (draw_y < 10'd6) c = 12'h112;
                    else if (draw_y >= 10'd28 && draw_y < 10'd62 && md < 22'd917504) begin
                        if (md >= 22'd819200 || draw_y < 10'd30 || draw_y >= 10'd60) c = 12'h99A;
                        else if (draw_y >= 10'd46 && draw_y < 10'd50 && md < 22'd589824)
                            c = s_chaos ? 12'h0FD : 12'hFC3;
                        else if (draw_y >= 10'd36 && draw_y < 10'd40 && md < 22'd393216) c = 12'hEEF;
                        else c = draw_y[2] ? 12'h136 : 12'h125;
                    end
                end
            endcase
        end
        s2_bg <= c;
        s2_wood <= wood && visible_row.fog < 2'd2;

        s2_bsh2 <= 0; s2_bsh1 <= 0; s2_psh <= 0;

        s2_bcov <= e_in[0] && e_s[0] < ONE24;
        begin
            logic [2:0] code;
            code = e_s[0] > 32'sd13086228 ? 3'd1 : 3'd2;
            if (e_in[1] && e_s[1] < ONE24) code = e_s[1] < (ONE24 >>> 3) ? 3'd5 : e_s[1] < (ONE24 >>> 1) ? 3'd4 : 3'd3;
            s2_bcode <= code;
        end

        for (int k = 0; k < 2; k++) begin
            s2_wcov[k] <= w_in[k];
            s2_wcol[k] <= s_w[k].tall ? (w_top[k] ? 12'hFDD : w_edge[k] ? 12'h711 : w_st[k] ? 12'hE22 : 12'hEEE)
                                      : (w_top[k] ? 12'hFE9 : w_edge[k] ? 12'h420 : w_st[k] ? 12'hF90 : 12'h222);
        end
        s2_xcov <= e_in[2] && e_s[2] < ONE24;
        s2_xrim <= e_s[2] > (x_coin ? 32'sd8053064 : 32'sd13086228);

        for (int i = 0; i < 10; i++) begin
            logic signed [31:0] hw, t, d;
            logic [5:0] ix;
            t = q_t[i]; d = q_d[i];
            ix = t[19:14];
            hw = $signed({14'd0, PROF[ix], 12'd0});
            s2_pcov[i] <= q_in[i] && t >= 0 && t < 32'sd983040 && (d < 0 ? -d : d) < hw;
            s2_pstr[i] <= ix == 6'd37 || ix == 6'd38 || ix == 6'd40 || ix == 6'd41;
            s2_pband[i] <= d < -((hw >>> 1) + (hw >>> 2)) ? 3'd2 : d < -(hw >>> 2) ? 3'd0 : d < (hw >>> 2) ? 3'd1 :
                           d < ((hw >>> 1) + (hw >>> 3)) ? 3'd2 : d < (hw - (hw >>> 3)) ? 3'd3 : 3'd4;
        end
    end

    localparam logic [11:0] HAZE = 12'h668;
    logic [11:0] s3_bg, s3_obj;
    logic s3_hit;
    logic [3:0] s3_ghost;
    always_ff @(posedge clk) s3_ghost <= s2_gin ? s2_ghost : 4'd0;
    typedef struct packed {
        logic [3:0] priority_rank;
        logic [3:0] object_id;
    } depth_candidate_t;
    localparam depth_candidate_t NO_FRAGMENT = '{4'd15, 4'd15};

    function automatic depth_candidate_t nearest(
        input depth_candidate_t first, second
    );
        if (second.priority_rank < first.priority_rank) return second;
        return first;
    endfunction

    wire depth_candidate_t depth_tree [1:31];
    for (genvar node = 1; node < 16; node++) begin : depth_nodes
        assign depth_tree[node] = nearest(depth_tree[2*node], depth_tree[2*node+1]);
    end
    for (genvar leaf = 0; leaf < 16; leaf++) begin : depth_leaves
        if (leaf == 0) begin : ball
            logic [3:0] ball_rank;
            always_comb begin

                case (^rank[10])
                    1'b0, 1'b1: ball_rank = rank[10];
                    default: ball_rank = 0;
                endcase
            end
            assign depth_tree[16+leaf] = (s2_bcov === 1'b1) ? {ball_rank, 4'd10} : NO_FRAGMENT;
        end else if (leaf <= 13) begin : object
            localparam int ID = leaf <= 10 ? leaf - 1 : leaf;
            wire covered;
            if (leaf <= 10) assign covered = s2_pcov[ID];
            else if (leaf <= 12) assign covered = s2_wcov[ID-11];
            else assign covered = s2_xcov;

            depth_candidate_t candidate;
            always_comb begin
                candidate = NO_FRAGMENT;
                if (covered && rank[ID] < 4'd15) candidate = {rank[ID], 4'(ID)};
            end
            assign depth_tree[16+leaf] = candidate;
        end else begin : empty
            assign depth_tree[16+leaf] = NO_FRAGMENT;
        end
    end

    localparam logic [11:0] BALL_PALETTE [0:3][0:2] =
        '{'{12'h25D,12'h48F,12'h9BF}, '{12'hC23,12'hE55,12'hF99},
          '{12'h2A4,12'h4D6,12'h9FA}, '{12'h93C,12'hB5E,12'hDAF}};
    localparam logic [11:0] PIN_PALETTE [0:2][0:4] =
        '{'{12'hFFF,12'hDDE,12'hBBC,12'h99A,12'h667},
          '{12'hBCD,12'h9AB,12'h789,12'h567,12'h345},
          '{12'hF33,12'hD22,12'hB12,12'h911,12'h611}};

    function automatic logic [11:0] pickup_shade(
        input logic coin, rim, flash, input logic [1:0] ball_team, input logic [2:0] tool_id
    );
        if (!coin) return rim ? 12'h627 : (ball_team == 2'd3 ? 12'h93C : 12'h25D);
        if (rim) return flash ? 12'hFE5 : 12'hFB2;
        case (tool_id)
            3'd1: return 12'h4BF;
            3'd2: return 12'h3E6;
            3'd3: return 12'h889;
            3'd4: return 12'hC5F;
            default: return 12'hF73;
        endcase
    endfunction

    function automatic logic [11:0] ball_shade(
        input logic [1:0] team, input logic [2:0] band,
        input logic powered, flash
    );
        logic [1:0] color_index;
        case (team)
            2'd0, 2'd1, 2'd2: color_index = team;
            default: color_index = 3;
        endcase
        case (band)
            3'd0: return 12'h111;
            3'd1: return powered ? (flash ? 12'hFE5 : 12'hF83) : dim(BALL_PALETTE[color_index][0], 2'd2);
            3'd2, 3'd3, 3'd4: return BALL_PALETTE[color_index][band - 3'd2];
            default: return 12'hFFF;
        endcase
    endfunction

    function automatic logic [11:0] pin_shade(
        input logic stripe, steel, input logic [2:0] band
    );
        logic [1:0] material;
        logic [2:0] shade;
        if (stripe) material = 2;
        else if (steel) material = 1;
        else material = 0;
        case (band)
            3'd0, 3'd1, 3'd2, 3'd3: shade = band;
            default: shade = 4;
        endcase
        return PIN_PALETTE[material][shade];
    endfunction

    always_ff @(posedge clk) begin
        logic [11:0] bg;
        logic [3:0] who;
        logic hit;
        logic [11:0] oc;
        bg = s2_bg;
        if (s2_wood) bg = grain(bg, s2_wtex, visible_row.fog[0]);
        if (s2_floor) begin
            if (s2_bsh2) bg = dim(bg, 2'd3);
            else if (s2_bsh1 || s2_psh) bg = dim(bg, 2'd2);
        end
        s3_bg <= mix(bg, HAZE, visible_row.fog);

        who = depth_tree[1].object_id;
        hit = who != 4'd15;

        case (who)
            4'd10: oc = ball_shade(s_color,s2_bcode,s_pwr && s_chaos,fcnt[3]);
            4'd11, 4'd12: oc = s2_wcol[who[0] ? 0 : 1];
            4'd13: oc = pickup_shade(x_coin,s2_xrim,fcnt[3],s_color,s_pk);
            4'd15: oc = 0;
            default: oc = pin_shade(s2_pstr[who],s_steel,s2_pband[who]);
        endcase
        s3_obj <= hit ? mix(oc, HAZE, ofog[who]) : 12'h000;
        s3_hit <= hit;
    end

    function automatic logic [11:0] ghost(input logic [11:0] c, input logic [11:0] h, input logic edg);
        logic [11:0] o;
        for (int k = 0; k < 3; k++) begin
            logic [6:0] a, b, v;
            a = {3'b0, c[4*k +: 4]}; b = {3'b0, h[4*k +: 4]};

            v = edg ? ((a << 2) + a + (b << 1) + b) >> 3
                    : ((a << 1) + a + (b << 2) + b) >> 3;
            o[4*k +: 4] = v[3:0];
        end
        return o;
    endfunction

    function automatic logic [11:0] bowler_tint(input logic[3:0] shade,input logic[1:0] team);
        logic [3:0] dim;
        dim={1'b0,shade[3:1]};
        return {team == 0 ? dim : shade,
                (team == 1 || team == 2) ? dim : shade,
                team[1] ? dim : shade};
    endfunction
    logic [11:0] s4;

    always_ff @(posedge clk) begin
        logic [11:0] c;
        c = s3_hit ? s3_obj : s3_bg;

        if (s3_ghost == 4'd15) s4 <= ghost(c, 12'hDDE, 1'b1);
        else if (s3_ghost != 0) s4 <= ghost(c, bowler_tint(s3_ghost,ball_color), 1'b0);
        else s4 <= c;
    end

    always_ff @(posedge clk) begin

        logic [11:0] o;
        case (hud_mode)
            2'd1: o = hud_rgb;
            2'd2: o = {1'b0, s4[11:9], 1'b0, s4[7:5], 1'b0, s4[3:1]} + 12'h112;
            2'd3: o = {1'b0, s4[11:9], 1'b0, s4[7:5], 1'b0, s4[3:1]} +
                      {1'b0, hud_rgb[11:9], 1'b0, hud_rgb[7:5], 1'b0, hud_rgb[3:1]};
            default: o = s4;
        endcase
        {red, green, blue} <= o;
    end
endmodule
