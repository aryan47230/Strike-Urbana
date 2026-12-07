// AI-assisted Strike-Urbana v2 pseudo-3D renderer (rewrite). Cite per course policy.
//
// Racing-the-beam perspective renderer, no frame buffer; two bitmap textures in block RAM:
//  * Camera: pinhole at (0, cam_y, cam_h) looking down the lane, focal length F = 1024 px,
//    horizon row HZ (lens shift so the long lane fills the screen).
//    A floor point at depth D appears on row HZ + F*h/D, so each row has one depth.
//  * Floor/back wall: per row (computed during the previous line with one divider and
//    one multiplier) the depth, world Y and the board step dU. Per pixel one accumulator
//    U (boards, Q16) gives the board, the gutter, the caps and the adjacent lanes
//    (lanes repeat every 64 boards). Texture mapping (rev10): the lane and approach wood
//    sample a 64 x 256 grain bitmap (assets/wood_texture.mem) at (U, row world Y), which is
//    perspective-correct by construction; far rows fall back to flat colour to avoid aliasing.
//    Rows past the pin deck become the pit and the
//    masking unit, a vertical plane behind the pins.
//  * Objects: the 60 Hz physics snapshot is projected once per frame (during vblank):
//    10 pins as affine "lathe profile" units (tilted and lying pins included), the ball
//    as a shaded sphere with highlight and three rolling finger holes, and ellipse
//    shadows under the ball and each pin. Objects are depth-ranked and drawn nearest-first.
//  * Bowler (rev10): a translucent, shaded humanoid seen from behind (original 4-pose, 16-level
//    texture in block RAM, assets/bowler_sprite.mem, texture-mapped onto a perspective billboard). It is a billboard at the bowler's world position, projected
//    with the same camera, so it scales with the setup, aim and pin-zoom views and leaves the
//    screen naturally once the camera passes it. Drawn last as a see-through ghost.
//  * Chaos mode (rev11/12): hazard zones painted on the lane rows they cover (frosted ice with
//    sparkles), lit guardrails,
//    a 16 in big ball, a pulsing rim on a powered-up ball, a purple / teal masking-unit palette.
//    rev12: a striped wall (a projected screen rectangle, depth-ranked with the pins and ball),
//    the power-up pickup as a floating coin that spins about its vertical axis (an ellipse whose
//    width follows |cos|, face tinted per tool), the narrow lane, and the ball's flight height.
//    The ramp, second wall and split ball were cut to fit the FPGA (their ports are unused).
// Latency: LAT = 5 clocks from draw_x/draw_y to red/green/blue. hud_* must arrive four
// clocks after their draw_x (bowling_hud does this).
module bowling_renderer
    import bowling_pkg::*;
#(
    parameter int HZ = 60
) (
    input  logic clk, rst,
    input  logic [9:0] draw_x, draw_y,
    input  logic frame_ce,                       // draw_x == 0 && draw_y == 480
    input  logic hold,                           // keep the last snapshot (CPU dry runs)
    // physics (live, latched at frame_ce)
    input  logic signed [31:0] ball_x, ball_y,
    input  logic ball_active, gutter,
    input  logic signed [15:0] spin_q,
    input  logic signed [31:0] pin_x [0:9],
    input  logic signed [31:0] pin_y [0:9],
    input  logic [2:0]  pin_state [0:9],
    input  logic [11:0] pin_tilt [0:9],
    input  logic signed [15:0] pin_ux [0:9],
    input  logic signed [15:0] pin_uy [0:9],
    // game / camera
    input  logic [3:0] stage,
    input  logic signed [31:0] cam_y,            // Q16 in
    input  logic [15:0] cam_h,                   // Q8 in
    input  logic signed [31:0] bowler_x,
    input  logic signed [6:0]  aim,
    input  logic signed [31:0] oil_end,
    input  logic aim_show,
    input  logic [1:0] ball_color,
    input  logic [1:0] sw_state,
    input  logic [7:0] anim,
    // chaos (rev11)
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
    // HUD overlay, aligned (see above)
    input  logic [1:0]  hud_mode,                // 0 none, 1 opaque, 2 dark panel, 3 half-tinted panel
    input  logic [11:0] hud_rgb,
    output logic [3:0] red, green, blue
);
    localparam int LAT = 5;
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8;
    localparam logic signed [31:0] HZ16   = 32'(HZ * 16);
    localparam logic signed [31:0] CX16   = 32'sd5120;          // 320 px, Q4
    localparam logic signed [31:0] IN1    = 32'sd65536;
    localparam logic signed [31:0] D_MIN  = 32'sd786432;        // 12 in
    localparam logic signed [31:0] BACK_Y = 32'(DECK_END) + 32'sd1966080;   // pit back, 30 in past the deck
    localparam logic signed [31:0] U_MID  = 32'sd2064384;       // 31.5 boards: lane centre
    localparam logic signed [31:0] KEY_MAX = 32'sh7FFF_FFFF;
    localparam logic signed [31:0] ONE24  = 32'sd16777216;
    localparam logic [2:0] PS_STANDING = 0, PS_WOBBLE = 1, PS_OFF = 4;

    // lathe profile of an original pin: half width in 1/16 in, quarter-inch steps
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

    // ================================================================ snapshot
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
    wire s_steel = s_chaos && s_iron && !(s_picked && s_pk == 3'(PK_HEAVY));   // iron pins until the heavy ball
    logic [5:0] s_a0, s_a1, s_b0, s_b1;
    logic signed [31:0] s_px [0:9], s_py [0:9];
    logic [2:0]  s_ps [0:9];
    logic [11:0] s_pt [0:9];
    logic signed [15:0] s_ux [0:9], s_uy [0:9];
    logic [7:0] fcnt;
    logic [13:0] phase;                 // ball roll angle, Q8 of 64 steps per turn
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
                    phase <= phase + 14'((dy >>> 7) + (dy >>> 10) + (dy >>> 11));   // 614/65536 = 1/107
            end
        end
    end
    always_comb for (int i = 0; i < 10; i++) standing_view[i] = s_ps[i] == PS_STANDING || s_ps[i] == PS_WOBBLE;

    // ================================================================ per-frame setup (vblank)
    // unit parameters
    // ellipses: 0 ball, 1 highlight, 2-4 holes, 5 ball shadow, 6-15 pin shadows, 16 split ball, 17 pickup coin
    logic [9:0] e_x0 [0:16], e_x1 [0:16], e_y0 [0:16], e_y1 [0:16];
    logic signed [31:0] e_u0sq [0:16], e_ds0 [0:16], e_dds [0:16], e_v0sq [0:16], e_dv0 [0:16], e_ddv [0:16];
    logic [9:0] q_x0 [0:9], q_x1 [0:9], q_y0 [0:9], q_y1 [0:9];
    logic signed [31:0] q_t0 [0:9], q_d0 [0:9], q_mtx [0:9], q_mty [0:9], q_mdx [0:9], q_mdy [0:9];
    // depth keys: 0-9 pins, 10 ball, 11-12 walls, 13 split ball, 14 pickup
    logic signed [31:0] key [0:13];
    logic [3:0] rank [0:13];
    logic [1:0] ofog [0:13];

    typedef enum logic [6:0] {
        F_IDLE, F_DW, F_SW,
        F_PJ0, F_PJ1, F_PJ2,
        F_EL0, F_EL1, F_EL2, F_EL3, F_EL4, F_EL5, F_EL6, F_EL7, F_EL8, F_EL9, F_EL10,
        F_B0, F_BOFF, F_B1, F_B2, F_B3, F_H0, F_H1, F_H2, F_H3, F_H4, F_S0, F_S1, F_S2,
        F_PSTART, F_P0, F_P1, F_P2, F_P3, F_P4, F_P5, F_P6, F_P7, F_P8, F_P9, F_P10, F_P11,
        F_P12, F_P13, F_P14, F_P15, F_P16, F_P17, F_P18, F_P19, F_P20, F_P21, F_P22, F_P23,
        F_P24, F_PNEXT, F_R0, F_R1, F_G0, F_G1, F_G2, F_G3, F_G4, F_G5,
        F_W0, F_W1, F_W2, F_W3, F_K0, F_K1, F_K2, F_U3,
        F_RQ
    } fst_t;
    fst_t fst, dv_ret, sw_ret, pj_ret, el_ret;

    // shared arithmetic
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

    // projection subroutine
    logic signed [31:0] pj_x, pj_y, pj_z, pj_d, pj_sx, pj_sy;
    logic pj_ok;
    // ellipse subroutine
    logic signed [31:0] el_cx, el_cy, el_rx, el_ry, el_du, el_dv, el_u0, el_v0;
    logic signed [42:0] el_t;
    logic [9:0] el_x0, el_x1, el_y0, el_y1;
    logic [4:0] el_idx;
    logic el_en;
    // ball
    logic signed [31:0] b_wx, b_wy, b_wz, b_cx, b_cy, b_r, h_m;
    (* rom_style = "distributed" *) logic signed [15:0] h_s, b_sb, b_cb;   // 64-entry sine: LUTs, not a BRAM tile each
    logic [1:0] hk;
    logic [2:0] bk;
    logic b_vis;
    // pins
    logic [3:0] pi;
    logic signed [31:0] p_x, p_y, p_zb, p_ls, p_zh, p_dxh, p_dyh, p_db, p_bsx, p_bsy, p_hsx, p_hsy;
    logic signed [31:0] p_ax, p_ay, p_g, p_e, p_q, p_w, p_mtx, p_mty, p_mdx, p_mdy, p_sd, p_rs;
    logic [31:0] p_a2;
    logic [15:0] p_alen;
    logic signed [42:0] p_acc;
    logic [15:0] p_s, p_c;
    logic [9:0] p_x0, p_x1, p_y0, p_y1;
    // rank
    logic [3:0] ri, rj, rcnt;
    // bowler ghost
    logic [9:0] g_x0, g_x1, g_y0, g_y1, g_bx0, g_by0;
    logic signed [31:0] g_t0, g_d0, g_step, g_sx, g_sy, g_h, g_ox, g_oy;
    logic [1:0] g_pose, g_pose_n;
    logic g_vis;
    logic signed [31:0] g_wy;
    // walls, pickup coin, ramp
    localparam logic wk = 1'b0;                          // one wall (wall1 was cut)
    logic [9:0] w_x0 [0:1], w_x1 [0:1], w_y0 [0:1], w_y1 [0:1];
    logic [2:0] w_sh [0:1];
    logic signed [31:0] w_sx, w_sy, w_hw;
    logic signed [31:0] u_r;
    logic signed [15:0] u_cos;
    logic x_coin;                                        // object 13 is the pickup coin (else the split ball)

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
        return d < 32'sd19660800 ? 2'd0 : d < 32'sd31457280 ? 2'd1 : d < 32'sd45875200 ? 2'd2 : 2'd3;
    endfunction

    // held / rolling ball position in the world
    always_comb begin
        logic signed [31:0] fall;
        b_vis = 0; b_wx = 0; b_wy = 0; b_wz = 32'sd278528;
        fall = 32'($unsigned(s_anim) * $unsigned(s_anim)) * 32'sd22938;
        if (s_stage == SETUP || s_stage == THINK || s_stage == MENU || s_stage == DROP) begin
            b_vis = 1;
            b_wx = s_bowler + 32'sd262144;                          // right hand, 4 in
            b_wy = s_sw == 2 ? -32'sd1310720 : -32'sd2621440;       // forward swing carries it 20 in
            b_wz = s_sw == 2 ? 32'sd786432 : s_sw == 1 ? 32'sd1572864 : 32'sd1966080;
            if (s_stage == DROP)
                b_wz = 32'sd1966080 - fall < 32'sd278528 ? 32'sd278528 : 32'sd1966080 - fall;
        end else if ((s_stage == ROLL || s_stage == REPLAY || s_stage == RESULT) && s_bact) begin
            b_vis = 1;
            b_wx = s_bx; b_wy = s_by;
            b_wz = (s_gut ? 32'sd163840 : s_big ? 32'sd524288 : 32'sd278528) + 32'(s_bz);   // 1.75 in lower in the gutter
        end
    end

    // bowler body: pose and world y follow the swing (inches Q16, foul line = 0)
    always_comb begin
        g_vis = 1; g_pose_n = 0; g_wy = -32'sd3145728;                 // stance 48 in behind the line
        if (s_stage == SETUP || s_stage == THINK || s_stage == DROP) begin
            g_pose_n = s_sw == 2 ? 2'd2 : s_sw == 1 ? 2'd1 : 2'd0;
            g_wy = s_sw == 2 ? -32'sd1966080 : s_sw == 1 ? -32'sd3014656 : -32'sd3145728;
        end else if (s_stage == ROLL || s_stage == RESULT) begin
            g_pose_n = 3; g_wy = -32'sd917504;                         // slid to 14 in behind the line
        end else g_vis = 0;
    end

    // multiplier operand select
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
            F_H0:   begin ma = 25'(b_r); mb = 18'(SIN64[6'(phase[13:8] + (hk == 0 ? 6'd0 : 6'd5) + 6'd16)]); end
            F_H1:   begin ma = 25'(h_m); mb = 18'(b_sb); end
            F_H2:   begin ma = 25'(h_m); mb = 18'(b_cb); end
            F_H3:   begin ma = 25'(el_rx); mb = 18'(h_s < 0 ? -h_s : h_s); end
            F_S2:   begin ma = 25'(div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q));
                          mb = 18'(pj_sy - HZ16); end
            F_P1:   begin ma = 25'sd157286; mb = 18'(p_s); end          // 2.4 in: a lying pin rests on its belly
            F_P2:   begin ma = 25'sd983040; mb = 18'(p_s); end          // 15 in pin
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
            F_P22:  begin ma = 25'sd144179; mb = 18'(p_s); end
            F_P24:  begin ma = 25'(div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q));
                          mb = 18'(pj_sy - HZ16); end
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
            for (int i = 0; i < 17; i++) begin e_x0[i] <= 10'd1023; e_y0[i] <= 10'd1023; e_x1[i] <= 0; e_y1[i] <= 0; end
            for (int i = 0; i < 10; i++) begin q_x0[i] <= 10'd1023; q_y0[i] <= 10'd1023; q_x1[i] <= 0; q_y1[i] <= 0; end
            for (int i = 0; i <= 13; i++) begin rank[i] <= 4'(i); key[i] <= KEY_MAX; ofog[i] <= 0; end
            for (int k = 0; k < 2; k++) begin w_x0[k] <= 10'd1023; w_y0[k] <= 10'd1023; w_x1[k] <= 0; w_y1[k] <= 0; end
            x_coin <= 0;
            g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0;
        end else begin
            case (fst)
            F_IDLE: if (setup_go) fst <= F_B0;
            F_DW:   if (div_done) fst <= dv_ret;
            F_SW:   if (sq_done) fst <= sw_ret;

            // ------------------------------------------------ project (pj_x, pj_y, pj_z) -> screen Q4
            F_PJ0: begin
                pj_d <= pj_y - s_camy;
                if (pj_y - s_camy < D_MIN) begin pj_ok <= 0; fst <= pj_ret; end
                else begin
                    pj_ok <= 1;
                    div_n <= 44'(pj_x) <<< 14; div_d <= 32'(pj_y - s_camy); div_go <= 1;
                    dv_ret <= F_PJ1; fst <= F_DW;
                end
            end
            F_PJ1: begin
                pj_sx <= sat20(44'(CX16) + div_q);
                div_n <= 44'(s_h16 - pj_z) <<< 14; div_d <= 32'(pj_d); div_go <= 1;
                dv_ret <= F_PJ2; fst <= F_DW;
            end
            F_PJ2: begin pj_sy <= sat20(44'(HZ16) + div_q); fst <= pj_ret; end

            // ------------------------------------------------ ellipse unit parameters
            F_EL0: begin
                logic signed [31:0] rx, ry, xa, xb, ya, yb;
                rx = el_rx < 16 ? 32'sd16 : el_rx > 16368 ? 32'sd16368 : el_rx;
                ry = el_ry < 16 ? 32'sd16 : el_ry > 16368 ? 32'sd16368 : el_ry;
                xa = (el_cx - rx) >>> 4; xb = (el_cx + rx + 15) >>> 4;
                ya = (el_cy - ry) >>> 4; yb = (el_cy + ry + 15) >>> 4;
                el_rx <= rx; el_ry <= ry;
                if (!el_en || xb < 0 || xa > 639 || yb < 0 || ya > 479) begin
                    e_x0[el_idx] <= 10'd1023; e_y0[el_idx] <= 10'd1023; e_x1[el_idx] <= 0; e_y1[el_idx] <= 0;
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
            F_EL5: begin e_u0sq[el_idx] <= 32'(mp >>> 8); fst <= F_EL6; end
            F_EL6: begin el_t <= mp; fst <= F_EL7; end
            F_EL7: begin
                e_ds0[el_idx] <= 32'(((el_t <<< 1) + mp) >>> 8);
                e_dds[el_idx] <= 32'((mp <<< 1) >>> 8);
                fst <= F_EL8;
            end
            F_EL8: begin e_v0sq[el_idx] <= 32'(mp >>> 8); fst <= F_EL9; end
            F_EL9: begin el_t <= mp; fst <= F_EL10; end
            F_EL10: begin
                e_dv0[el_idx] <= 32'(((el_t <<< 1) + mp) >>> 8);
                e_ddv[el_idx] <= 32'((mp <<< 1) >>> 8);
                e_x0[el_idx] <= el_x0; e_x1[el_idx] <= el_x1; e_y0[el_idx] <= el_y0; e_y1[el_idx] <= el_y1;
                fst <= el_ret;
            end

            // ------------------------------------------------ ball: body, highlight, holes, shadow
            F_B0: begin
                b_sb <= SIN64[6'(s_spin >>> 3)];
                b_cb <= SIN64[6'((s_spin >>> 3) + 8'sd16)];
                if (!b_vis) begin bk <= 0; key[10] <= KEY_MAX; fst <= F_BOFF; end
                else begin pj_x <= b_wx; pj_y <= b_wy; pj_z <= b_wz; pj_ret <= F_B1; fst <= F_PJ0; end
            end
            F_BOFF: begin
                el_en <= 0; el_idx <= 5'(bk); bk <= bk + 1'b1;
                el_ret <= bk == 3'd5 ? F_PSTART : F_BOFF; fst <= F_EL0;
            end
            F_B1: begin
                if (!pj_ok) begin bk <= 0; key[10] <= KEY_MAX; fst <= F_BOFF; end
                else begin
                    b_cx <= pj_sx; b_cy <= pj_sy; key[10] <= pj_d; ofog[10] <= fog_of(pj_d);
                    div_n <= (s_big ? 44'sd524288 : 44'sd278528) <<< 14; div_d <= 32'(pj_d); div_go <= 1; dv_ret <= F_B2; fst <= F_DW;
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
                hk <= 0; el_ret <= F_H0; fst <= F_EL0;
            end
            F_H0: begin                                   // grip point on the rolling sphere
                h_s <= SIN64[6'(phase[13:8] + (hk == 0 ? 6'd0 : 6'd5))];
                h_m <= 32'(mp >>> 14);                    // r cos(theta)
                fst <= F_H1;
            end
            F_H1: begin
                logic signed [31:0] off;
                off = (b_r >>> 2) - (b_r >>> 5);
                el_cx <= b_cx + 32'(mp >>> 14) + (hk == 1 ? -off : hk == 2 ? off : 32'sd0);
                fst <= F_H2;
            end
            F_H2: begin
                el_cy <= b_cy - 32'(mp >>> 14);
                el_rx <= hk == 0 ? (b_r >>> 2) - (b_r >>> 5) : (b_r >>> 3) + (b_r >>> 4) - (b_r >>> 6);
                fst <= F_H3;
            end
            F_H3: begin
                el_ry <= 32'(mp >>> 14);                  // foreshortened by |sin theta|
                el_en <= h_s < -16'sd4915; el_idx <= 5'd2 + 5'(hk);
                el_ret <= hk == 2 ? F_S0 : F_H4; fst <= F_EL0;
            end
            F_H4: begin hk <= hk + 1'b1; fst <= F_H0; end
            F_S0: begin pj_x <= b_wx; pj_y <= b_wy + IN1; pj_z <= 0; pj_ret <= F_S1; fst <= F_PJ0; end
            F_S1: begin
                if (!pj_ok) begin el_en <= 0; el_idx <= 5; el_ret <= F_PSTART; fst <= F_EL0; end
                else begin
                    el_cx <= pj_sx; el_cy <= pj_sy;
                    div_n <= (s_big ? 44'sd614400 : 44'sd327680) <<< 14; div_d <= 32'(pj_d); div_go <= 1; dv_ret <= F_S2; fst <= F_DW;
                end
            end
            F_S2: begin
                el_rx <= div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q);
                el_ry <= 32'(mp >>> 14);
                el_en <= 1; el_idx <= 5; el_ret <= F_PSTART; fst <= F_EL0;
            end

            // ------------------------------------------------ pins
            F_PSTART: begin pi <= 0; fst <= F_P0; end
            F_P0: begin
                if (pi == 4'd10) fst <= F_W0;
                else begin
                    logic [11:0] tv;
                    p_x <= s_px[pi]; p_y <= s_py[pi];
                    tv = s_pt[pi];
                    if (s_ps[pi] == PS_WOBBLE) tv = 12'(fcnt[3] ? 4'd15 - fcnt[3:0] : fcnt[3:0]) * 12'd10;
                    p_s <= TSIN[tv[9:4]]; p_c <= TSIN[6'd63 - tv[9:4]];
                    if (s_ps[pi] == PS_OFF) begin
                        q_x0[pi] <= 10'd1023; q_y0[pi] <= 10'd1023; q_x1[pi] <= 0; q_y1[pi] <= 0;
                        key[pi] <= KEY_MAX;
                        el_en <= 0; el_idx <= 5'd6 + 5'(pi); el_ret <= F_PNEXT; fst <= F_EL0;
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
                    q_x0[pi] <= 10'd1023; q_y0[pi] <= 10'd1023; q_x1[pi] <= 0; q_y1[pi] <= 0; key[pi] <= KEY_MAX;
                    el_en <= 0; el_idx <= 5'd6 + 5'(pi); el_ret <= F_PNEXT; fst <= F_EL0;
                end else begin
                    p_db <= pj_d; p_bsx <= pj_sx; p_bsy <= pj_sy;
                    pj_x <= p_x + p_dxh; pj_y <= p_y + p_dyh; pj_z <= p_zh; pj_ret <= F_P7; fst <= F_PJ0;
                end
            end
            F_P7: begin
                if (!pj_ok) begin
                    q_x0[pi] <= 10'd1023; q_y0[pi] <= 10'd1023; q_x1[pi] <= 0; q_y1[pi] <= 0; key[pi] <= KEY_MAX;
                    el_en <= 0; el_idx <= 5'd6 + 5'(pi); el_ret <= F_PNEXT; fst <= F_EL0;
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
                    q_x0[pi] <= 10'd1023; q_y0[pi] <= 10'd1023; q_x1[pi] <= 0; q_y1[pi] <= 0; key[pi] <= KEY_MAX;
                    fst <= F_P21;                               // off screen, the shadow may still show
                end else begin
                    p_x0 <= clampx(xa, 10'd639); p_x1 <= clampx(xb, 10'd639);
                    p_y0 <= clampx(ya, 10'd479); p_y1 <= clampx(yb, 10'd479);
                    fst <= F_P17;
                end
            end
            F_P17: begin p_acc <= mp; fst <= F_P18; end
            F_P18: begin q_t0[pi] <= 32'((p_acc + mp) >>> 4); fst <= F_P19; end
            F_P19: begin p_acc <= mp; fst <= F_P20; end
            F_P20: begin
                q_d0[pi] <= 32'((p_acc + mp) >>> 4);
                q_mtx[pi] <= p_mtx; q_mty[pi] <= p_mty; q_mdx[pi] <= p_mdx; q_mdy[pi] <= p_mdy;
                q_x0[pi] <= p_x0; q_x1[pi] <= p_x1; q_y0[pi] <= p_y0; q_y1[pi] <= p_y1;
                key[pi] <= p_db; ofog[pi] <= fog_of(p_db);
                fst <= F_P21;
            end
            F_P21: begin
                pj_x <= p_x + (p_dxh >>> 1); pj_y <= p_y + (p_dyh >>> 1) + 32'sd98304; pj_z <= 0;
                pj_ret <= F_P22; fst <= F_PJ0;
            end
            F_P22: begin
                if (!pj_ok) begin el_en <= 0; el_idx <= 5'd6 + 5'(pi); el_ret <= F_PNEXT; fst <= F_EL0; end
                else begin
                    el_cx <= pj_sx; el_cy <= pj_sy; p_sd <= pj_d;
                    p_rs <= 32'sd216269 + 32'(mp >>> 14);       // 3.3 in standing, 5.5 in lying
                    fst <= F_P23;
                end
            end
            F_P23: begin div_n <= 44'(p_rs) <<< 14; div_d <= 32'(p_sd); div_go <= 1; dv_ret <= F_P24; fst <= F_DW; end
            F_P24: begin
                el_rx <= div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd16 ? 32'sd16 : 32'(div_q);
                el_ry <= 32'(mp >>> 14);
                el_en <= 1; el_idx <= 5'd6 + 5'(pi); el_ret <= F_PNEXT; fst <= F_EL0;
            end
            F_PNEXT: begin pi <= pi + 1'b1; fst <= F_P0; end

            // ------------------------------------------------ chaos walls: projected rectangles
            F_W0: begin
                if (!s_chaos || s_w[wk].y == 0) begin
                    w_x0[wk] <= 10'd1023; w_y0[wk] <= 10'd1023; w_x1[wk] <= 0; w_y1[wk] <= 0;
                    key[4'd11 + 4'(wk)] <= KEY_MAX; fst <= F_K0;
                end else begin
                    pj_x <= s_wx[wk]; pj_y <= 32'(s_w[wk].y) <<< 20; pj_z <= 0; pj_ret <= F_W1; fst <= F_PJ0;
                end
            end
            F_W1: begin
                if (!pj_ok) begin
                    w_x0[wk] <= 10'd1023; w_y0[wk] <= 10'd1023; w_x1[wk] <= 0; w_y1[wk] <= 0;
                    key[4'd11 + 4'(wk)] <= KEY_MAX; fst <= F_K0;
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
                // hazard stripes about a third of the wall height wide
                w_sh[wk] <= h >= 32'sd2048 ? 3'd5 : h >= 32'sd1024 ? 3'd4 : h >= 32'sd512 ? 3'd3 : h >= 32'sd256 ? 3'd2 : 3'd1;
                fst <= F_K0;
            end
            // ------------------------------------------------ object 13: pickup coin or split ball (never both:
            // the split ball only exists once its coin has been picked up)
            F_K0: begin
                u_cos <= SIN64[6'(fcnt[5:0] + 6'd16)];
                if (s_chaos && s_pk != 0 && !s_picked) begin
                    x_coin <= 1; pj_x <= 32'(s_pkx) <<< 17; pj_y <= 32'(s_pky) <<< 20;
                    pj_z <= 32'sd786432 + (32'(SIN64[fcnt[7:2]]) <<< 3);       // floats 12 in up, bobs +-2 in
                    pj_ret <= F_K1; fst <= F_PJ0;
                end else begin key[13] <= KEY_MAX; el_en <= 0; el_idx <= 5'd16; el_ret <= F_RQ; fst <= F_EL0; end
            end
            F_K1: begin
                if (!pj_ok) begin key[13] <= KEY_MAX; el_en <= 0; el_idx <= 5'd16; el_ret <= F_RQ; fst <= F_EL0; end
                else begin
                    key[13] <= pj_d; ofog[13] <= fog_of(pj_d); el_cx <= pj_sx; el_cy <= pj_sy;
                    div_n <= (x_coin ? 44'sd393216 : 44'sd278528) <<< 14; div_d <= 32'(pj_d); div_go <= 1;   // 6 in coin / ball
                    dv_ret <= F_K2; fst <= F_DW;
                end
            end
            F_K2: begin
                logic signed [31:0] r;
                r = div_q > 44'sd16368 ? 32'sd16368 : div_q < 44'sd32 ? 32'sd32 : 32'(div_q);
                u_r <= r; el_ry <= r; el_rx <= r;
                if (x_coin) fst <= F_U3;                                   // coin: edge-on width r*|cos|
                else begin el_en <= 1; el_idx <= 5'd16; el_ret <= F_RQ; fst <= F_EL0; end
            end
            F_U3: begin el_rx <= 32'(mp >>> 14); el_en <= 1; el_idx <= 5'd16; el_ret <= F_RQ; fst <= F_EL0; end
            F_RQ: begin ri <= 0; rj <= 0; rcnt <= 0; fst <= F_R0; end

            // ------------------------------------------------ depth rank (0 = nearest)
            F_R0: fst <= F_R1;
            F_R1: begin
                logic [3:0] c;
                c = rcnt + ((key[rj] < key[ri] || (key[rj] == key[ri] && rj < ri)) ? 4'd1 : 4'd0);
                if (rj == 4'd13) begin
                    rank[ri] <= c; rcnt <= 0; rj <= 0;
                    if (ri == 4'd13) fst <= F_G0; else ri <= ri + 1'b1;
                end else begin rcnt <= c; rj <= rj + 1'b1; end
            end

            // ------------------------------------------------ bowler ghost billboard
            F_G0: begin
                if (!g_vis) begin g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0; fst <= F_IDLE; end
                else if (s_stage == SETUP && g_wy - s_camy < 32'sd6291456) begin
                    // zoomed (pin) view: camera is past the bowler, so keep it over the shoulder:
                    // 96 in ahead of the camera, sunk 30 in so head and shoulders sit low on screen
                    pj_x <= s_bowler; pj_y <= s_camy + 32'sd6291456; pj_z <= -32'sd1966080;
                    pj_ret <= F_G1; fst <= F_PJ0;
                end else begin pj_x <= s_bowler; pj_y <= g_wy; pj_z <= 0; pj_ret <= F_G1; fst <= F_PJ0; end
            end
            F_G1: begin
                if (!pj_ok || pj_d < 32'sd2621440) begin                // behind or too close (40 in)
                    g_x0 <= 10'd1023; g_y0 <= 10'd1023; g_x1 <= 0; g_y1 <= 0; fst <= F_IDLE;
                end else begin
                    g_sx <= pj_sx; g_sy <= pj_sy;
                    div_n <= 44'sd3145728 <<< 14; div_d <= 32'(pj_d);     // 48 in tall -> Q4 px
                    div_go <= 1; dv_ret <= F_G2; fst <= F_DW;
                end
            end
            F_G2: begin
                logic signed [31:0] h;
                h = div_q > 44'sd65535 ? 32'sd65535 : div_q < 44'sd256 ? 32'sd256 : 32'(div_q);
                g_h <= h;
                div_n <= 44'sd134217728; div_d <= 32'(h);              // 128 texels * Q16 * Q4 / h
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

    // ================================================================ per-row setup (floor / wall)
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
    logic signed [31:0] n_dsel, n_du, n_u0, n_y, n_zw, n_xc, n_ua;
    logic [1:0] n_mode;
    // current-row registers
    logic [1:0] r_mode, r_fog, r_zone;
    logic signed [31:0] r_du, r_u0, r_y, r_zrel, r_ua;
    logic r_seam, r_foul, r_appr, r_deck, r_gloss, r_dots, r_aim, r_stripe;
    logic [2:0] r_hz, x_hz;
    logic [15:0] r_ahw [0:3];
    // next-row staging
    logic [1:0] x_fog, x_zone;
    logic signed [31:0] x_zrel;
    logic x_seam, x_foul, x_appr, x_deck, x_gloss, x_dots, x_aim, x_stripe;
    logic [15:0] x_ahw [0:3];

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
                n_zw <= s_h16 - 32'(rp >>> 4);                 // h - syr * D_back / F
                rs <= 4'd5;
            end
            4'd5: begin n_xc <= s_bowler + 32'(rp >>> 16); rs <= 4'd6; end
            4'd6: begin
                logic signed [31:0] y, zw;
                y = n_y; zw = n_zw;
                n_ua <= U_MID + 32'(rp >>> 16);
                x_fog <= n_mode == RM_WALL ? 2'd3 : fog_of(n_dsel);
                x_seam <= n_du < 32'sd16384;
                x_foul <= y > -32'sd39322 && y < 32'sd39322;
                x_appr <= y <= -32'sd39322;
                x_deck <= y >= 32'(PIN_Y0) - 32'sd393216;
                x_gloss <= y > 0 && y < s_oil && y[22:16] < 7'd10;
                x_dots <= y > 32'sd5455872 && y < 32'sd5554176;  // 83.25 .. 84.75 in
                x_hz <= 3'd0;                                      // chaos hazard zone of this row
                if (y[31:26] == 0) begin
                    if (s_ta != 0 && y[25:20] >= s_a0 && y[25:20] < s_a1) x_hz <= s_ta;
                end
                x_aim <= s_aimshow && y > 32'sd393216 && y < 32'sd11796480 && y[18];
                for (int n = 0; n < 4; n++) begin
                    logic signed [31:0] rel;
                    rel = ARROW_TIP[n] - y;
                    x_ahw[n] <= rel >= 0 && rel < 32'sd458752 ? 16'((rel >>> 4) + (rel >>> 6)) : 16'd0;
                end
                x_zone <= zw < 0 ? 2'd0 : zw < 32'sd1310720 ? 2'd1 : zw < 32'sd3670016 ? 2'd2 : 2'd3;
                x_zrel <= zw - 32'sd1441792;
                x_stripe <= zw >= 32'sd2883584 && zw < 32'sd3080192;
                rs <= 4'd7;
            end
            4'd7: if (draw_x == 10'd799) begin
                r_mode <= n_mode; r_du <= n_du; r_u0 <= n_u0; r_y <= n_y; r_ua <= n_ua;
                r_fog <= x_fog; r_seam <= x_seam; r_foul <= x_foul; r_appr <= x_appr; r_deck <= x_deck;
                r_gloss <= x_gloss; r_dots <= x_dots; r_aim <= x_aim; r_zone <= x_zone; r_zrel <= x_zrel;
                r_stripe <= x_stripe; r_hz <= x_hz;
                for (int n = 0; n < 4; n++) r_ahw[n] <= x_ahw[n];
                rs <= 4'd0;
            end
            default: rs <= 0;
        endcase
    end

    // ================================================================ pixel units (stage 1)
    logic signed [31:0] U;
    always_ff @(posedge clk) U <= draw_x == 10'd0 ? r_u0 : U + r_du;

    logic e_in [0:16];
    logic signed [31:0] e_s [0:16];
    logic q_in [0:9];
    logic signed [31:0] q_t [0:9], q_d [0:9];
    genvar gi;
    generate
        for (gi = 0; gi < 17; gi++) begin : g_ell
            ell_unit eu (.clk, .dx(draw_x), .dy(draw_y), .x0(e_x0[gi]), .x1(e_x1[gi]), .y0(e_y0[gi]),
                .y1(e_y1[gi]), .u0sq(e_u0sq[gi]), .ds0(e_ds0[gi]), .dds(e_dds[gi]), .v0sq(e_v0sq[gi]),
                .dv0(e_dv0[gi]), .ddv(e_ddv[gi]), .in(e_in[gi]), .s(e_s[gi]));
        end
        for (gi = 0; gi < 10; gi++) begin : g_pin
            pin_unit pu (.clk, .dx(draw_x), .dy(draw_y), .x0(q_x0[gi]), .x1(q_x1[gi]), .y0(q_y0[gi]),
                .y1(q_y1[gi]), .t0(q_t0[gi]), .d0(q_d0[gi]), .mtx(q_mtx[gi]), .mty(q_mty[gi]),
                .mdx(q_mdx[gi]), .mdy(q_mdy[gi]), .in(q_in[gi]), .t(q_t[gi]), .d(q_d[gi]));
        end
    endgenerate
    logic g_in;
    logic signed [31:0] g_t, g_d;
    pin_unit gu (.clk, .dx(draw_x), .dy(draw_y), .x0(g_x0), .x1(g_x1), .y0(g_y0), .y1(g_y1),
        .t0(g_t0), .d0(g_d0), .mtx(32'sd0), .mty(g_step), .mdx(g_step), .mdy(32'sd0),
        .in(g_in), .t(g_t), .d(g_d));
    // chaos wall coverage (one wall since rev12's level cut)
    logic w_in [0:1], w_top [0:1], w_edge [0:1], w_st [0:1];
    assign w_in[1] = 1'b0; assign w_top[1] = 1'b0; assign w_edge[1] = 1'b0; assign w_st[1] = 1'b0;
    always_ff @(posedge clk) begin
        for (int k = 0; k < 1; k++) begin
            logic [10:0] sum;
            sum = 11'(draw_x - w_x0[k]) + 11'(draw_y - w_y0[k]);
            w_in[k] <= draw_x >= w_x0[k] && draw_x <= w_x1[k] && draw_y >= w_y0[k] && draw_y <= w_y1[k];
            w_top[k] <= draw_y <= w_y0[k] + 10'd1;
            w_edge[k] <= draw_x == w_x0[k] || draw_x == w_x1[k] || draw_y == w_y1[k];
            w_st[k] <= sum[w_sh[k]];
        end
    end
    (* rom_style = "block" *) logic [3:0] GHOST [0:32767];
    initial $readmemh("C:/Users/aryan/ECE385Final/assets/bowler_sprite.mem", GHOST);
    logic [3:0] s2_ghost;
    logic s2_gin;
    always_ff @(posedge clk) begin
        s2_ghost <= GHOST[{g_pose, g_t[22:16], g_d[21:16]}];
        s2_gin <= g_in && g_t >= 0 && g_t < 32'sd8388608 && g_d >= 0 && g_d < 32'sd4194304;
    end

    // ================================================================ stage 2: classify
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
    // wood grain: add (tex - 8)/2 (near) or /4 (mid distance) to every channel, saturated
    function automatic logic [11:0] grain(input logic [11:0] c, input logic [3:0] t, input logic far);
        logic signed [5:0] d, v;
        d = far ? ($signed({2'b0, t}) - 6'sd8) >>> 2 : ($signed({2'b0, t}) - 6'sd8) >>> 1;
        for (int k = 0; k < 3; k++) begin
            v = $signed({2'b0, c[k*4 +: 4]}) + d;
            grain[k*4 +: 4] = v < 0 ? 4'd0 : v > 6'sd15 ? 4'd15 : v[3:0];
        end
    endfunction

    function automatic logic [11:0] dim(input logic [11:0] c, input logic [1:0] k);   // k/8 darker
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
        for (int j = 0; j < 3; j++) o[4*j +: 4] = c[4*j +: 4] > 4'd13 ? 4'd15 : c[4*j +: 4] + 4'd2;
        return o;
    endfunction
    function automatic logic [2:0] arrow_n(input logic [5:0] b);
        case (b)
            6'd31: return 3'd0;
            6'd26, 6'd36: return 3'd1;
            6'd21, 6'd41: return 3'd2;
            6'd16, 6'd46: return 3'd3;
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

    // ---------------------------------------------------- wood texture (bitmap, perspective-correct)
    // 64 x 256 texels of grain brightness: U (boards, per pixel) selects the column, the row's
    // world Y (2 in per texel) the line; each 4-board group is offset so the repeat is hidden.
    (* rom_style = "block" *) logic [3:0] WOOD [0:16383];
    initial $readmemh("C:/Users/aryan/ECE385Final/assets/wood_texture.mem", WOOD);
    logic [3:0] s2_wtex;
    logic s2_wood;
    always_ff @(posedge clk) s2_wtex <= WOOD[{8'(r_y[24:17] + {U[21:18], 4'b0110}), U[17:12]}];
    logic s2_bcov;
    logic [2:0] s2_bcode;
    logic s2_wcov [0:1];
    logic [11:0] s2_wcol [0:1];
    logic s2_xcov, s2_xrim;
    logic s2_pcov [0:9], s2_pstr [0:9];
    logic [2:0] s2_pband [0:9];

    always_ff @(posedge clk) begin
        // ---------------------------------------------------- background
        logic signed [9:0] lane_i;
        logic [21:0] ul;
        logic [5:0] bi;
        logic [15:0] bf, bfd;
        logic [11:0] c;
        logic other, wood;
        lane_i = 10'(U >>> 22);
        ul = U[21:0]; bi = U[21:16]; bf = U[15:0];
        bfd = bf[15] ? bf - 16'd32768 : 16'd32768 - bf;          // distance from board centre
        other = lane_i != 0;
        c = 12'h000;
        wood = 0;
        s2_floor <= r_mode == RM_FLOOR;
        if (r_mode == RM_FLOOR) begin
            logic [1:0] tone;
            tone = {bi[0] ^ bi[3] ^ lane_i[0], bi[1] ^ bi[4]};
            if (r_appr) begin
                wood = 1;
                c = tone[0] ? 12'hB84 : 12'hC95;
                if (r_seam && bf < r_du[15:0]) c = 12'h853;
            end else if (ul >= 22'd786432 && ul < 22'd3342336) begin              // lane boards
                wood = 1;
                case (tone)
                    2'd0: c = 12'hEA6; 2'd1: c = 12'hD95; 2'd2: c = 12'hEB6; default: c = 12'hC95;
                endcase
                if (r_deck) c = tone[0] ? 12'hFC8 : 12'hEB7;
                if (r_seam && bf < r_du[15:0]) c = 12'h963;
                begin
                    logic [2:0] an;
                    an = arrow_n(bi);
                    if (an != 3'd7 && bfd < r_ahw[an[1:0]]) c = 12'h722;
                end
                if (r_dots && dot_b(bi) && bfd < 16'd12000) c = 12'h632;
                if (r_gloss && (ul > 22'd1409024 ? ul - 22'd1409024 : 22'd1409024 - ul) < 22'd655360 + 22'd65536)
                    c = brighten(c);
                if (r_hz != 0 && !r_deck && !other) begin
                    case (r_hz)
                        3'(HZ_ICE): begin                       // frosted ice, twinkling sparkles
                            c = tone[0] ? 12'hBDF : 12'hCEF;
                            if ((U[18:16] ^ r_y[19:17] ^ fcnt[5:3]) == 3'd0 && bf < 16'h2800) c = 12'hFFF;
                        end
                        default: ;
                    endcase
                end
                if (s_narrow && !other && !r_deck) begin           // Gutter Alley: 20 in lane, deep channels
                    logic [21:0] ad;
                    ad = ul > 22'd2064384 ? ul - 22'd2064384 : 22'd2064384 - ul;
                    if (ad >= 22'd615850) begin
                        wood = 0;
                        c = ad < 22'd714154 ? (s_rails ? (fcnt[4] ? 12'hDFF : 12'hAEF) : 12'h99A) :
                            ad < 22'd780000 ? (s_rails ? 12'h3BE : 12'h778) : 12'h445;
                    end
                end
                if (!other && r_aim) begin
                    logic signed [31:0] da;
                    da = U - r_ua;
                    if ((da < 0 ? -da : da) < (r_du > 32'sd36000 ? r_du : 32'sd36000)) c = 12'hFD2;
                end
            end else if (ul >= 22'd216924 && ul < 22'd3911762) begin              // gutters
                logic [21:0] gd;
                gd = ul < 22'd786432 ? (ul > 22'd501678 ? ul - 22'd501678 : 22'd501678 - ul)
                                     : (ul > 22'd3627016 ? ul - 22'd3627016 : 22'd3627016 - ul);
                c = gd < 22'd131072 ? 12'h99A : gd < 22'd229376 ? 12'h778 : 12'h556;
                if (s_rails && !s_narrow && !other && !r_deck)    // lit guardrail along the gutter
                    c = gd < 22'd98304 ? (fcnt[4] ? 12'hDFF : 12'hAEF) : gd < 22'd196608 ? 12'h3BE : 12'h146;
                if (r_deck) c = dim(c, 2'd1);
            end else begin                                                        // caps between lanes
                c = (ul < 22'd216924 && ul > 22'd150000) || (ul >= 22'd3911762 && ul < 22'd3980000) ? 12'hBBB : 12'h532;
                if (r_deck) c = 12'h321;
            end
            if (r_foul) begin c = 12'h211; wood = 0; end
            if (other) c = dim(c, 2'd2);
        end else if (r_mode == RM_PIT) begin
            c = 12'h111;
        end else begin
            case (r_zone)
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
                        v = r_zrel - ((ax >>> 1) + (ax >>> 3));
                        if (v >= 0 && v < 32'sd196608) c = 12'hFFF;
                        else if (v >= 32'sd327680 && v < 32'sd524288) c = 12'hE22;
                        if (r_stripe) c = s_chaos ? 12'h0FD : 12'hFC3;
                    end else c = 12'h112;
                end
                default: c = r_zrel[20] ? 12'h224 : 12'h113;
            endcase
        end
        s2_bg <= c;
        s2_wood <= wood && r_fog < 2'd2;          // far rows would alias: plain colour there

        // ---------------------------------------------------- shadows
        s2_bsh2 <= e_in[5] && e_s[5] < (ONE24 >>> 1);
        s2_bsh1 <= e_in[5] && e_s[5] < ONE24;
        begin
            logic any;
            any = 0;
            for (int i = 6; i < 16; i++) if (e_in[i] && e_s[i] < ONE24) any = 1;
            s2_psh <= any;
        end

        // ---------------------------------------------------- ball
        s2_bcov <= e_in[0] && e_s[0] < ONE24;
        begin
            logic [2:0] code;
            code = e_s[0] > 32'sd13086228 ? 3'd1 : 3'd2;                       // rim beyond 0.78
            if (e_in[1] && e_s[1] < ONE24) code = e_s[1] < (ONE24 >>> 3) ? 3'd5 : e_s[1] < (ONE24 >>> 1) ? 3'd4 : 3'd3;
            for (int i = 2; i < 5; i++) if (e_in[i] && e_s[i] < ONE24) code = 3'd0;
            s2_bcode <= code;
        end

        // ---------------------------------------------------- chaos objects
        for (int k = 0; k < 2; k++) begin
            s2_wcov[k] <= w_in[k];
            s2_wcol[k] <= s_w[k].tall ? (w_top[k] ? 12'hFDD : w_edge[k] ? 12'h711 : w_st[k] ? 12'hE22 : 12'hEEE)
                                      : (w_top[k] ? 12'hFE9 : w_edge[k] ? 12'h420 : w_st[k] ? 12'hF90 : 12'h222);
        end
        s2_xcov <= e_in[16] && e_s[16] < ONE24;
        s2_xrim <= e_s[16] > (x_coin ? 32'sd8053064 : 32'sd13086228);   // coin: gold rim outside 0.6

        // ---------------------------------------------------- pins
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

    // ================================================================ stage 3: pick and shade
    localparam logic [11:0] HAZE = 12'h668;
    logic [11:0] s3_bg, s3_obj;
    logic s3_hit;
    logic [3:0] s3_ghost;
    always_ff @(posedge clk) s3_ghost <= s2_gin ? s2_ghost : 4'd0;
    always_ff @(posedge clk) begin
        logic [11:0] bg;
        logic [3:0] best;
        logic [3:0] who;
        logic hit;
        logic [11:0] oc;
        bg = s2_bg;
        if (s2_wood) bg = grain(bg, s2_wtex, r_fog[0]);
        if (s2_floor) begin
            if (s2_bsh2) bg = dim(bg, 2'd3);
            else if (s2_bsh1 || s2_psh) bg = dim(bg, 2'd2);
        end
        s3_bg <= mix(bg, HAZE, r_fog);

        best = 4'd15; who = 4'd15; hit = 0;
        if (s2_bcov) begin best = rank[10]; who = 4'd10; hit = 1; end
        for (int i = 0; i < 10; i++)
            if (s2_pcov[i] && rank[i] < best) begin best = rank[i]; who = 4'(i); hit = 1; end
        for (int k = 0; k < 2; k++)
            if (s2_wcov[k] && rank[11 + k] < best) begin best = rank[11 + k]; who = 4'(11 + k); hit = 1; end
        if (s2_xcov && rank[13] < best) begin best = rank[13]; who = 4'd13; hit = 1; end
        oc = 12'h000;
        if (who == 4'd11 || who == 4'd12) oc = mix(s2_wcol[who[0] ? 0 : 1], HAZE, ofog[who]);
        else if (who == 4'd13) begin
            logic [11:0] f;
            if (!x_coin) f = s2_xrim ? 12'h627 : (s_color == 2'd3 ? 12'h93C : 12'h25D);
            else if (s2_xrim) f = fcnt[3] ? 12'hFE5 : 12'hFB2;              // twinkling gold rim
            else case (s_pk)                                                  // face tinted by the tool
                3'd1: f = 12'h4BF;  3'd2: f = 12'h3E6;  3'd3: f = 12'h889;  3'd4: f = 12'hC5F;  default: f = 12'hF73;
            endcase
            oc = mix(f, HAZE, ofog[13]);
        end else if (who == 4'd10) begin
            logic [11:0] base, light, lighter;
            case (s_color)
                2'd0: begin base = 12'h25D; light = 12'h48F; lighter = 12'h9BF; end
                2'd1: begin base = 12'hC23; light = 12'hE55; lighter = 12'hF99; end
                2'd2: begin base = 12'h2A4; light = 12'h4D6; lighter = 12'h9FA; end
                default: begin base = 12'h93C; light = 12'hB5E; lighter = 12'hDAF; end
            endcase
            case (s2_bcode)
                3'd0: oc = 12'h111;
                3'd1: oc = s_pwr && s_chaos ? (fcnt[3] ? 12'hFE5 : 12'hF83) : dim(base, 2'd2);
                3'd2: oc = base;
                3'd3: oc = light;
                3'd4: oc = lighter;
                default: oc = 12'hFFF;
            endcase
            oc = mix(oc, HAZE, ofog[10]);
        end else if (hit) begin
            logic [2:0] bd;
            bd = 3'd0;
            for (int i = 0; i < 10; i++) if (who == 4'(i)) begin
                bd = s2_pband[i];
                if (s2_pstr[i])
                    case (s2_pband[i])
                        3'd0: oc = 12'hF33; 3'd1: oc = 12'hD22; 3'd2: oc = 12'hB12; 3'd3: oc = 12'h911; default: oc = 12'h611;
                    endcase
                else if (s_steel)                                // iron pins: dark brushed steel
                    case (s2_pband[i])
                        3'd0: oc = 12'hBCD; 3'd1: oc = 12'h9AB; 3'd2: oc = 12'h789; 3'd3: oc = 12'h567; default: oc = 12'h345;
                    endcase
                else
                    case (s2_pband[i])
                        3'd0: oc = 12'hFFF; 3'd1: oc = 12'hDDE; 3'd2: oc = 12'hBBC; 3'd3: oc = 12'h99A; default: oc = 12'h667;
                    endcase
                oc = mix(oc, HAZE, ofog[i]);
            end
        end
        s3_obj <= oc; s3_hit <= hit;
    end

    // ================================================================ stage 4 + HUD
    // overflow-safe blend: (3 c + 5 h) / 8
    function automatic logic [11:0] ghost(input logic [11:0] c, input logic [11:0] h, input logic edg);
        logic [11:0] o;
        for (int k = 0; k < 3; k++) begin
            logic [6:0] a, b, v;
            a = {3'b0, c[4*k +: 4]}; b = {3'b0, h[4*k +: 4]};
            // body 5/8 toward the shade; silhouette texels 3/8 (anti-aliased edge)
            v = edg ? (a + a + a + a + a + b + b + b) >> 3 : (a + a + a + b + b + b + b + b) >> 3;
            o[4*k +: 4] = v[3:0];
        end
        return o;
    endfunction
    logic [11:0] s4;
    always_ff @(posedge clk) begin
        logic [11:0] c;
        c = s3_hit ? s3_obj : s3_bg;
        // see-through shaded bowler: 5/8 toward a lit, slightly blue grey (shade 1..14);
        // silhouette texels (15) blend 3/8 toward a light rim so the outline is not jagged
        if (s3_ghost == 4'd15) s4 <= ghost(c, 12'hDDE, 1'b1);
        else if (s3_ghost != 0) s4 <= ghost(c, {s3_ghost, s3_ghost, s3_ghost + 4'd1}, 1'b0);
        else s4 <= c;
    end

    always_ff @(posedge clk) begin
        logic [11:0] o;
        case (hud_mode)
            2'd1: o = hud_rgb;
            2'd2: o = {1'b0, s4[11:9], 1'b0, s4[7:5], 1'b0, s4[3:1]} + 12'h112;
            2'd3: o = {1'b0, s4[11:9], 1'b0, s4[7:5], 1'b0, s4[3:1]} +          // translucent tint
                      {1'b0, hud_rgb[11:9], 1'b0, hud_rgb[7:5], 1'b0, hud_rgb[3:1]};
            default: o = s4;
        endcase
        {red, green, blue} <= o;
    end
endmodule
