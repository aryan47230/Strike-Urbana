// AI-assisted Strike-Urbana v2 shared constants. Cite per course policy.
// ONE source of truth: rtl/bowling_physics.sv, rtl/bowling_renderer.sv,
// rtl/nunchuk_swing.sv and models/physics_model.py all read these values.
//
// Physics units: position Q16 inches (x: 0 = centre board, y: 0 = foul line),
// velocity Q16 inches per 240 Hz substep, collision geometry Q10 inches,
// unit vectors Q14.  Keep every "localparam int NAME = value;" on one line:
// the Python model parses them with a regex.
package bowling_pkg;
    // ---------------------------------------------------------------- lane
    localparam int LANE_HALF   = 1359872;   // 20.75 in (41.5 in lane)
    localparam int GUTTER_X    = 1662976;   // 25.375 in, ball centre in the gutter
    localparam int WALL_X      = 1966080;   // 30 in, kickback plates
    localparam int RELEASE_Y   = 0;
    localparam int DECK_END    = 50802196;  // 775.2 in: 2 ft behind the 7-10 row
    localparam int OIL_END_HOUSE  = 31457280;  // 40 ft
    localparam int OIL_END_MEDIUM = 29884416;  // 38 ft (earlier, bigger hook)
    localparam int OIL_END_SPORT  = 34603008;  // 44 ft (less room to hook)
    localparam int OIL_RAMP    = 3932160;   // 5 ft transition
    // ---------------------------------------------------------------- pins (true 12 in spacing)
    localparam int PIN_X0 = 0;        localparam int PIN_Y0 = 47185920;   // 720 in (60 ft)
    localparam int PIN_X1 = -393216;  localparam int PIN_Y1 = 47866990;
    localparam int PIN_X2 = 393216;   localparam int PIN_Y2 = 47866990;
    localparam int PIN_X3 = -786432;  localparam int PIN_Y3 = 48548060;
    localparam int PIN_X4 = 0;        localparam int PIN_Y4 = 48548060;
    localparam int PIN_X5 = 786432;   localparam int PIN_Y5 = 48548060;
    localparam int PIN_X6 = -1179648; localparam int PIN_Y6 = 49229130;
    localparam int PIN_X7 = -393216;  localparam int PIN_Y7 = 49229130;
    localparam int PIN_X8 = 393216;   localparam int PIN_Y8 = 49229130;
    localparam int PIN_X9 = 1179648;  localparam int PIN_Y9 = 49229130;
    // ---------------------------------------------------------------- bodies (Q10 inches)
    localparam int BALL_R  = 4352;    // 8.5 in ball
    localparam int PIN_R   = 2440;    // 4.766 in belly
    localparam int CAPS_R  = 1800;    // lying pin capsule radius
    localparam int PIN_SEG = 11264;   // 11 in base-to-head segment of a lying pin
    localparam int SIN_TILT [16] = '{0, 1713, 3406, 5063, 6664, 8192, 9630, 10963, 12176, 13255, 14189, 14968, 15582, 16026, 16294, 16384};
    // ---------------------------------------------------------------- ball / lane model
    localparam int SPEED_MIN = 57671;   // 12 mph
    localparam int SPEED_REF = 81701;   // 17 mph
    localparam int SPEED_MAX = 105731;  // 22 mph
    localparam int TAN_STEP  = 137;     // aim step 0.12 degrees (tan, Q16); angle -40..40
    localparam int HOOK_OIL  = 5;     // spin strength on oil (rev9: x2 overall)
    localparam int HOOK_MID  = 60;
    localparam int HOOK_DRY  = 120;   // max spin at 17 mph from centre reaches the gutter
    localparam int HOOK_SHIFT = 24;
    localparam int SPIN_DECAY_MID = 6;  // spin -= spin*k >> 12 per substep
    localparam int SPIN_DECAY_DRY = 14;
    localparam int DRAG_OIL  = 120;     // vy -= vy*k >> 20 per substep
    localparam int DRAG_DRY  = 340;
    // ---------------------------------------------------------------- collisions (Q8 factors)
    localparam int K_FROM_BALL        = 300;  // pin dv per closing speed (ball 4.3x pin, tuned)
    localparam int K_FROM_PIN_TO_BALL = 77;   // ball reaction
    localparam int K_PIN_PIN          = 208;  // equal masses, e about 0.6
    localparam int WALL_E    = 180;           // kickback restitution 0.7
    localparam int J_FALL    = 600;           // Q12 in/substep (about 2 mph)
    localparam int J_WOBBLE  = 150;
    localparam int WOBBLE_K  = 85;            // fall chance = imp*K >> 8 (of 256)
    localparam int WOBBLE_T  = 120;           // 0.5 s + up to 0.53 s random
    localparam int JITTER    = 2845;          // +/-10 degrees fall-direction jitter (Q14)
    localparam int TILT_RATE0 = 2;
    localparam int TILT_ACC   = 1;
    localparam int TILT_IMP_SHIFT = 11;
    localparam int FRIC_TOPPLE = 8;
    localparam int FRIC_DOWN   = 5;
    localparam int V_STOP      = 64;
    localparam int V_QUIET     = 400;
    localparam int SETTLE_STEPS = 180;        // 0.75 s quiet
    localparam int MAX_STEPS    = 2400;       // 10 s hard cap
    // ---------------------------------------------------------------- swing detector (raw ADC counts)
    localparam int ACC_ZERO   = 512;          // Nunchuk 0 g reading, all axes
    localparam int G_NOMINAL  = 207;          // measured |a| at rest in team logs
    localparam int ROLL_CENTER = -7;          // 8-bit angle (256 = 360 deg) of a straight release
    localparam int ROLL_DEAD   = 14;          // about 20 degrees (rev16: was 10; a loose wrist no longer hooks)
    localparam int ROLL_FULL   = 24;          // ~34 degrees beyond dead zone = full spin (rev9: more sensitive)
    localparam int ROLL_SIGN   = 1;           // flip to -1 if hooks feel reversed
    localparam int ROLL_ABS_SHIFT = 1;        // spin angle = (roll-centre)>>>1 + twist
    localparam int FWD_ON      = 72;          // |a| - g >= 0.35 g: forward swing (bottom of arc)
    localparam int FWD_SAMPLES = 2;           // consecutive samples to confirm it
    localparam int ROLL_GATE   = 62;          // only trust roll above 0.3 g excess
    localparam int MOVE_EX     = 52;          // 0.25 g excess counts as movement
    localparam int MOVE_CHORD2 = 11449;       // (0.5 g)^2 orientation change = backswing
    localparam int SAT_LEVEL   = 505;         // |axis - 512| at the ADC rail
    localparam int SPEED_S_LO  = 150;         // isqrt(excess*256) giving SPEED_MIN
    localparam int SPEED_K     = 192;         // Q16 in/substep per sqrt unit
    localparam int SAT_BONUS   = 600;         // per saturated sample, capped at 10
    localparam int PERFECT_WIN = 30;          // samples (150 ms) after the peak
    localparam int LATE_LIMIT  = 200;         // 1 s after the peak with no release: re-arm
    localparam int DROP_MIN_T  = 20;          // 100 ms of grip before a drop can happen
    localparam int STICK_SPIN  = 48;          // joystick bias during grip (accessibility)
    localparam int STICK_SPIN_ON = 90;        // rev16: stick must be pushed this far (was 40) to add spin
    localparam int PULL_MAX    = 3;           // rev16: late-release pull cap in aim steps (was 8, ~12 in at the pins)
    // ---------------------------------------------------------------- CPU (aims solved with the golden model)
    localparam int CPU_X0     = 655360;   // 10 in right of centre (board ~10)
    localparam int CPU_SPIN   = 45;          // rev9: halved with the doubled spin strength
    localparam int CPU_SPEED  = 84104;    // 17.5 mph
    localparam int CPU_AIM_HOUSE  = 0;    // reaches the 1-3 pocket (x = +2.5..3 in)
    localparam int CPU_AIM_MEDIUM = 1;
    localparam int CPU_AIM_SPORT  = -1;
    localparam int MPH_Q16    = 4806;     // one mph in Q16 in/substep
    localparam int POCKET_X   = 196608;   // 3 in, Hard adapts its line toward this entry
    // ---------------------------------------------------------------- chaos mode (rev12)
    // Ramps, moving walls, sand, the second hazard zone and the
    // split ball were cut to fit the FPGA: their fields stay in the level record but are always 0.
    // Zones, walls, ramps and pickups sit at y in 16 in units (0 = foul line, 45 = head pin);
    // their x is in 2 in units (signed), half-widths in inches.
    localparam int HZ_NONE = 0;
    localparam int HZ_ICE = 1;               // no hook, speeds the ball up
    localparam int HZ_SLICK = 2;             // reverse oil: the hook pulls the other way
    localparam int HZ_SAND = 3;              // heavy drag
    localparam int HZ_BOOST = 4;             // short strong push forward
    localparam int HZ_PAD = 5;               // rev16 launch pad: a jump taken here is a super jump
    localparam int DRAG_ICE = -1800;         // negative drag = speed gain (vy*k >> 20 per substep)
    localparam int DRAG_SAND = 3500;
    localparam int DRAG_BOOST = -8000;
    localparam int HOOK_SLICK = -120;
    localparam int VY_CAP = 140000;          // 29 mph: ice and boost never run away
    localparam int WIND_SHIFT = 2;           // wind field x4 Q16 in per substep^2
    // ball flight (jump with C, ramps)
    localparam int GRAV = 439;               // Q16 in per substep^2 (1 g at 240 Hz)
    localparam int JUMP_VZ = 32180;          // 18 in apex: clears a low wall
    localparam int RAMP_VZ = 47980;          // 40 in apex: clears a tall wall
    localparam int WALL_LOW = 655360;        // 10 in
    localparam int WALL_TALL = 1835008;      // 28 in
    localparam int PIN_TOP = 983040;         // 15 in: a ball higher than this flies over pins
    localparam int RAMP_HW = 524288;         // 8 in ramp half-width
    localparam int RAMP_TOP = 524288;        // 8 in lip at the end of the ramp
    localparam int RAMP_LEN = 3145728;       // 48 in long
    localparam int BLOCK_BACK = 2359296;     // 36 in: a blocked ball is gone after rolling back this far
    localparam int PK_R = 655360;            // 10 in pickup reach
    localparam int NARROW_HALF = 655360;     // 10 in: Gutter Alley lane half-width
    localparam int GUTTER_XN = 983040;       // 15 in: ball centre in a narrow-lane gutter
    // power-up pickups
    localparam int PK_NONE = 0;
    localparam int PK_BIG = 1;
    localparam int PK_RAILS = 2;
    localparam int PK_HEAVY = 3;
    localparam int PK_SPIN = 4;
    localparam int PK_SPLIT = 5;
    localparam int BALL_R_BIG = 6144;        // rev20: 12 in ball (Q10 radius 6 in); 16 in was still too easy
    localparam int BALL_RQ_BIG = 393216;     // the same radius in Q16 (walls, renderer)
    localparam int RAIL_X = 1081344;         // 16.5 in: ball centre limit with guardrails
    localparam int RAIL_X_BIG = 966656;      // 14.75 in: rail limit for the 12 in big ball
    localparam int RAIL_XN = 376832;         // 5.75 in on the narrow lane
    localparam int K_HEAVY_BALL = 420;       // heavy ball: pins fly harder
    localparam int K_HEAVY_BACK = 30;        // and the ball barely deflects
    // goal kinds
    localparam int G_SCORE = 0;              // points: pins + 10 per strike
    localparam int G_CLEAR = 1;              // clear the split rack
    typedef struct packed {
        logic [5:0] y; logic signed [5:0] x; logic [4:0] hw; logic tall, move;
    } chaos_wall_t;
    typedef struct packed {
        logic kind;                          // G_SCORE / G_CLEAR
        logic [4:0] goal;
        logic [3:0] shots;
        logic rack;                          // G_CLEAR racks: 0 wide splits, 1 baby splits
        logic [2:0] ta; logic [5:0] a0, a1;  // hazard zone A: type, first and end unit
        logic [2:0] tb; logic [5:0] b0, b1;  // hazard zone B
        logic signed [2:0] wind;             // + = toward the right
        logic jump, iron, narrow;            // C jumps / pins only fall to the heavy ball / 2 ft lane
        chaos_wall_t w0, w1;
        logic [5:0] ry; logic signed [5:0] rx;   // ramp: end unit (0 = none), centre
        logic [2:0] pk; logic [5:0] py; logic signed [5:0] px;   // pickup kind and place
    } chaos_lvl_t;
    localparam int N_LEVELS = 6;
    localparam chaos_wall_t NOWALL = '{6'd0, 6'sd0, 5'd0, 1'b0, 1'b0};
    // rev16: six levels, getting harder. Gutter Alley and Hook Around are replaced by Bank Shot;
    // Hop Over needs a timed jump from the launch pad; the ice speeds the ball up more.
    function automatic chaos_lvl_t chaos_level(input logic [3:0] n);
        //                kind goal  shots rack  zone A                zone B                  wind  jump iron narrow  walls                                                   ramp          pickup
        case (n)
            4'd0: return '{1'b0, 5'd15, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};   // FIRST ROLL
            4'd1: return '{1'b0, 5'd18, 4'd3, 1'b0, 3'(HZ_ICE), 6'd12, 6'd30, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};   // ICE RINK
            4'd2: return '{1'b0, 5'd18, 4'd3, 1'b0, 3'(HZ_PAD), 6'd12, 6'd15, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b1, 1'b0, 1'b0,
                           '{6'd20, 6'sd0, 5'd24, 1'b1, 1'b0}, NOWALL, 6'd0, 6'sd0, 3'(PK_NONE), 6'd0, 6'sd0};                                                                   // HOP OVER: jump on the pad
            4'd3: return '{1'b0, 5'd15, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b1, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_HEAVY), 6'd8, 6'sd4};  // IRON PINS
            // rev20: one tall wall right of centre at ~29 ft; grab the rails, bounce off the left rail into the pins
            4'd4: return '{1'b0, 5'd12, 4'd3, 1'b0, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0,
                           '{6'd22, 6'sd3, 5'd14, 1'b1, 1'b0}, NOWALL, 6'd0, 6'sd0, 3'(PK_RAILS), 6'd10, -6'sd3};                            // BANK SHOT
            default: return '{1'b1, 5'd2, 4'd4, 1'b1, 3'(HZ_NONE), 6'd0, 6'd0, 3'(HZ_NONE), 6'd0, 6'd0, 3'sd0, 1'b0, 1'b0, 1'b0, NOWALL, NOWALL, 6'd0, 6'sd0, 3'(PK_BIG), 6'd8, 6'sd0};     // TWIN PINS
        endcase
    endfunction
    // split racks for G_CLEAR, by shot (bit i = pin i+1)
    //   rack 1 (Twin Pins): 2-3, 4-5, 5-6, 8-9 (rack 0, wide splits, is unused since Split City was cut)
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
