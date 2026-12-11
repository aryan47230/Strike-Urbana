// AI-assisted Strike-Urbana v2 shared constants. Cite per course policy.
package bowling_pkg;

    localparam int LANE_HALF   = 1359872;
    localparam int GUTTER_X    = 1662976;
    localparam int WALL_X      = 1966080;
    localparam int RELEASE_Y   = 0;
    localparam int DECK_END    = 50802196;
    localparam int OIL_END_HOUSE  = 31457280;
    localparam int OIL_END_MEDIUM = 29884416;
    localparam int OIL_END_SPORT  = 34603008;
    localparam int OIL_RAMP    = 3932160;

    localparam int PIN_X0 = 0;        localparam int PIN_Y0 = 47185920;
    localparam int PIN_X1 = -393216;  localparam int PIN_Y1 = 47866990;
    localparam int PIN_X2 = 393216;   localparam int PIN_Y2 = 47866990;
    localparam int PIN_X3 = -786432;  localparam int PIN_Y3 = 48548060;
    localparam int PIN_X4 = 0;        localparam int PIN_Y4 = 48548060;
    localparam int PIN_X5 = 786432;   localparam int PIN_Y5 = 48548060;
    localparam int PIN_X6 = -1179648; localparam int PIN_Y6 = 49229130;
    localparam int PIN_X7 = -393216;  localparam int PIN_Y7 = 49229130;
    localparam int PIN_X8 = 393216;   localparam int PIN_Y8 = 49229130;
    localparam int PIN_X9 = 1179648;  localparam int PIN_Y9 = 49229130;

    localparam int BALL_R  = 4352;
    localparam int PIN_R   = 2440;
    localparam int CAPS_R  = 1800;
    localparam int PIN_SEG = 11264;
    localparam int SIN_TILT [16] = '{0, 1713, 3406, 5063, 6664, 8192, 9630, 10963, 12176, 13255, 14189, 14968, 15582, 16026, 16294, 16384};

    localparam int SPEED_MIN = 57671;
    localparam int SPEED_REF = 81701;
    localparam int SPEED_MAX = 105731;
    localparam int TAN_STEP  = 137;
    localparam int HOOK_OIL  = 5;
    localparam int HOOK_MID  = 60;
    localparam int HOOK_DRY  = 120;
    localparam int HOOK_SHIFT = 24;
    localparam int SPIN_DECAY_MID = 6;
    localparam int SPIN_DECAY_DRY = 14;
    localparam int DRAG_OIL  = 120;
    localparam int DRAG_DRY  = 340;

    localparam int K_FROM_BALL        = 300;
    localparam int K_FROM_PIN_TO_BALL = 77;
    localparam int K_PIN_PIN          = 208;
    localparam int WALL_E    = 180;
    localparam int J_FALL    = 600;
    localparam int J_WOBBLE  = 150;
    localparam int J_SLOW_K  = 6545;
    localparam int WOBBLE_K  = 85;
    localparam int WOBBLE_T  = 120;
    localparam int JITTER    = 2845;
    localparam int TILT_RATE0 = 2;
    localparam int TILT_ACC   = 1;
    localparam int TILT_IMP_SHIFT = 11;
    localparam int FRIC_TOPPLE = 8;
    localparam int FRIC_DOWN   = 5;
    localparam int V_STOP      = 64;
    localparam int V_QUIET     = 400;
    localparam int SETTLE_STEPS = 180;
    localparam int MAX_STEPS    = 2400;

    localparam int ACC_ZERO   = 512;
    localparam int G_NOMINAL  = 207;
    localparam int ROLL_CENTER = -7;
    localparam int ROLL_DEAD   = 5;
    localparam int ROLL_FULL   = 60;
    localparam int ROLL_SCALE  = 68;
    localparam int ROLL_SIGN   = -1;
    localparam int ROLL_ABS_SHIFT = 1;
    localparam int FWD_ON      = 72;
    localparam int FWD_SAMPLES = 2;
    localparam int ROLL_GATE   = 62;
    localparam int MOVE_EX     = 52;
    localparam int MOVE_CHORD2 = 11449;
    localparam int SAT_LEVEL   = 505;
    localparam int SPEED_S_LO  = 150;
    localparam int SPEED_K     = 192;
    localparam int SAT_BONUS   = 600;
    localparam int PERFECT_WIN = 30;
    localparam int LATE_LIMIT  = 200;
    localparam int DROP_MIN_T  = 20;
    localparam int STICK_SPIN  = 48;
    localparam int STICK_SPIN_ON = 90;
    localparam int PULL_MAX    = 3;

    localparam int CPU_X0     = 655360;
    localparam int CPU_SPIN   = 45;
    localparam int CPU_SPEED  = 84104;
    localparam int CPU_AIM_HOUSE  = 0;
    localparam int CPU_AIM_MEDIUM = 1;
    localparam int CPU_AIM_SPORT  = -1;
    localparam int MPH_Q16    = 4806;
    localparam int POCKET_X   = 196608;

    localparam int HZ_NONE = 0;
    localparam int HZ_ICE = 1;
    localparam int HZ_SLICK = 2;
    localparam int HZ_SAND = 3;
    localparam int HZ_BOOST = 4;
    localparam int HZ_PAD = 5;
    localparam int DRAG_ICE = -1800;
    localparam int DRAG_SAND = 3500;
    localparam int DRAG_BOOST = -8000;
    localparam int HOOK_SLICK = -120;
    localparam int VY_CAP = 140000;
    localparam int WIND_SHIFT = 2;

    localparam int GRAV = 439;
    localparam int JUMP_VZ = 32180;
    localparam int RAMP_VZ = 47980;
    localparam int WALL_LOW = 655360;
    localparam int WALL_TALL = 1835008;
    localparam int PIN_TOP = 983040;
    localparam int RAMP_HW = 524288;
    localparam int RAMP_TOP = 524288;
    localparam int RAMP_LEN = 3145728;
    localparam int BLOCK_BACK = 2359296;
    localparam int PK_R = 655360;
    localparam int NARROW_HALF = 655360;
    localparam int GUTTER_XN = 983040;

    localparam int PK_NONE = 0;
    localparam int PK_BIG = 1;
    localparam int PK_RAILS = 2;
    localparam int PK_HEAVY = 3;
    localparam int PK_SPIN = 4;
    localparam int PK_SPLIT = 5;
    localparam int BALL_R_BIG = 6144;
    localparam int BALL_RQ_BIG = 393216;
    localparam int RAIL_X = 1081344;
    localparam int RAIL_X_BIG = 966656;
    localparam int RAIL_XN = 376832;
    localparam int K_HEAVY_BALL = 420;
    localparam int K_HEAVY_BACK = 30;

    localparam int G_SCORE = 0;
    localparam int G_CLEAR = 1;
    typedef struct packed {
        logic [5:0] y; logic signed [5:0] x; logic [4:0] hw; logic tall, move;
    } chaos_wall_t;
    typedef struct packed {
        logic kind;
        logic [4:0] goal;
        logic [3:0] shots;
        logic rack;
        logic [2:0] ta; logic [5:0] a0, a1;
        logic [2:0] tb; logic [5:0] b0, b1;
        logic signed [2:0] wind;
        logic jump, iron, narrow;
        chaos_wall_t w0, w1;
        logic [5:0] ry; logic signed [5:0] rx;
        logic [2:0] pk; logic [5:0] py; logic signed [5:0] px;
    } chaos_lvl_t;
    localparam int N_LEVELS = 6;
    localparam chaos_wall_t NOWALL = '{6'd0, 6'sd0, 5'd0, 1'b0, 1'b0};

    function automatic chaos_lvl_t chaos_level(input logic [3:0] n);

        case (n)
            4'd0: return '{1'b0, 5'd15, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};
            4'd1: return '{1'b0, 5'd18, 4'd3, 1'b0, 3'(HZ_ICE), 6'd12, 6'd30, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};
            4'd2: return '{1'b0, 5'd18, 4'd3, 1'b0, 3'(HZ_PAD), 6'd12, 6'd15, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b1, 1'b0, 1'b0,
                           '{6'd20, 6'sd0, 5'd24, 1'b1, 1'b0}, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};
            4'd3: return '{1'b0, 5'd15, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b1, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_HEAVY), 6'd8, 6'sd4};

            4'd4: return '{1'b0, 5'd12, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0,
                           '{6'd22, 6'sd3, 5'd14, 1'b1, 1'b0}, NOWALL, 6'd0, 6'sd0, 3'(PK_RAILS), 6'd10, -6'sd3};
            default: return '{1'b1, 5'd2, 4'd4, 1'b1, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_BIG), 6'd8, 6'sd0};
        endcase
    endfunction

    function automatic logic [9:0] chaos_split(input logic rk, input logic [1:0] s);
        case ({rk, s})
            3'd0: return 10'b1001000000;
            3'd1: return 10'b0000101000;
            3'd2: return 10'b1000001000;
            3'd3: return 10'b0001100000;
            3'd4: return 10'b0000000110;
            3'd5: return 10'b0000011000;
            3'd6: return 10'b0000110000;
            default: return 10'b0110000000;
        endcase
    endfunction
endpackage
