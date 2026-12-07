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
    localparam int ROLL_DEAD   = 7;           // about 10 degrees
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
    // ---------------------------------------------------------------- CPU (aims solved with the golden model)
    localparam int CPU_X0     = 655360;   // 10 in right of centre (board ~10)
    localparam int CPU_SPIN   = 45;          // rev9: halved with the doubled spin strength
    localparam int CPU_SPEED  = 84104;    // 17.5 mph
    localparam int CPU_AIM_HOUSE  = 0;    // reaches the 1-3 pocket (x = +2.5..3 in)
    localparam int CPU_AIM_MEDIUM = 1;
    localparam int CPU_AIM_SPORT  = -1;
    localparam int MPH_Q16    = 4806;     // one mph in Q16 in/substep
    localparam int POCKET_X   = 196608;   // 3 in, Hard adapts its line toward this entry
    // ---------------------------------------------------------------- chaos mode (rev11)
    // Hazard zones are in 16 in units of ball y (0 = foul line, 45 = head pin).
    localparam int HZ_NONE = 0;
    localparam int HZ_ICE = 1;               // no hook, speeds the ball up
    localparam int HZ_SLICK = 2;             // reverse oil: the hook pulls the other way
    localparam int HZ_SAND = 3;              // heavy drag
    localparam int HZ_BOOST = 4;             // short strong push forward
    localparam int DRAG_ICE = -1000;         // negative drag = speed gain (vy*k >> 20 per substep)
    localparam int DRAG_SAND = 3500;
    localparam int DRAG_BOOST = -8000;
    localparam int HOOK_SLICK = -120;
    localparam int VY_CAP = 140000;          // 29 mph: ice and boost never run away
    localparam int BALL_R_BIG = 6528;        // 12.75 in ball (Q10 radius 6.375 in)
    localparam int RAIL_X = 1081344;         // 16.5 in: ball centre limit with guardrails
    localparam int RAIL_X_BIG = 974848;      // 14.875 in for the big ball
    localparam int K_HEAVY_BALL = 420;       // heavy ball: pins fly harder
    localparam int K_HEAVY_BACK = 30;        // and the ball barely deflects
    // power-ups
    localparam int PU_NONE = 0;
    localparam int PU_BIG = 1;
    localparam int PU_RAILS = 2;
    localparam int PU_HEAVY = 3;
    localparam int PU_SPIN = 4;
    localparam int PU_X2 = 5;
    localparam int PU_X3 = 6;
    localparam int PU_SLOW = 7;
    // goal kinds
    localparam int G_SCORE = 0;              // points (pins + 10 per strike) x multiplier
    localparam int G_CLEAR = 1;              // clear the split rack
    localparam int G_TARGET = 2;             // knock down the gold pin
    localparam int G_STREAK = 3;             // strikes in a row
    typedef struct packed {
        logic [1:0] kind;
        logic [6:0] goal;
        logic [3:0] shots;
        logic [2:0] ta; logic [5:0] a0, a1;  // hazard zone A: type, first and end unit
        logic [2:0] tb; logic [5:0] b0, b1;  // hazard zone B
        logic signed [2:0] wind;             // Q16 in per substep^2, + = toward the right
        logic [7:0] pool;                    // power-ups the spinner may land on (bit 0 = none)
    } chaos_lvl_t;
    function automatic chaos_lvl_t chaos_level(input logic [2:0] n);
        case (n)                       // kind      goal  shots  zone A           zone B           wind   pool
            3'd0: return '{2'(G_SCORE),  7'd30, 4'd3, 3'(HZ_NONE),  6'd0,  6'd0,  3'(HZ_NONE),  6'd0,  6'd0,  3'sd0,  8'b00100111}; // WARM UP
            3'd1: return '{2'(G_SCORE),  7'd40, 4'd3, 3'(HZ_ICE),   6'd12, 6'd30, 3'(HZ_NONE),  6'd0,  6'd0,  3'sd0,  8'b00111101}; // ICE RINK
            3'd2: return '{2'(G_SCORE),  7'd40, 4'd3, 3'(HZ_SLICK), 6'd26, 6'd38, 3'(HZ_NONE),  6'd0,  6'd0,  3'sd0,  8'b00111011}; // SLICK TRICK
            3'd3: return '{2'(G_CLEAR),  7'd2,  4'd4, 3'(HZ_NONE),  6'd0,  6'd0,  3'(HZ_NONE),  6'd0,  6'd0,  3'sd0,  8'b00001111}; // SPLIT CITY
            3'd4: return '{2'(G_SCORE),  7'd45, 4'd3, 3'(HZ_SAND),  6'd18, 6'd28, 3'(HZ_NONE),  6'd0,  6'd0,  3'sd2,  8'b11101001}; // SANDSTORM
            3'd5: return '{2'(G_TARGET), 7'd3,  4'd5, 3'(HZ_NONE),  6'd0,  6'd0,  3'(HZ_NONE),  6'd0,  6'd0, -3'sd1,  8'b10000111}; // BULLSEYE
            3'd6: return '{2'(G_SCORE),  7'd50, 4'd3, 3'(HZ_BOOST), 6'd5,  6'd8,  3'(HZ_SLICK),  6'd30, 6'd40, -3'sd1,  8'b11111111}; // TURBO LANE
            default: return '{2'(G_STREAK), 7'd3, 4'd8, 3'(HZ_ICE), 6'd10, 6'd22, 3'(HZ_NONE),  6'd0,  6'd0,  3'sd0,  8'b00001011}; // STRIKE STREAK
        endcase
    endfunction
    // split racks for G_CLEAR, by shot: 2-7, 3-10, 5-10, 6-7-10 (bit i = pin i+1)
    function automatic logic [9:0] chaos_split(input logic [1:0] s);
        case (s)
            2'd0: return 10'b0001000010;
            2'd1: return 10'b1000000100;
            2'd2: return 10'b1000010000;
            default: return 10'b1001100000;
        endcase
    endfunction
endpackage
