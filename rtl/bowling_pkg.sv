// AI-assisted shared fixed-point geometry. Units are inches times 256 (signed 24-bit).
// Velocities are world units per 240 Hz substep. Legacy arcade coordinates are
// deliberately not substituted until the M1 engine and projection adapter are integrated.
package bowling_pkg;
    localparam integer WORLD_FRACTION = 8;
    localparam integer PHYSICS_HZ = 240;
    localparam integer VIDEO_HZ = 60;
    localparam integer LANE_HALF = 5312;
    localparam integer HEAD_PIN_Y = 184320;
    localparam integer PIN_HALF_SPACING = 1536;
    localparam integer PIN_ROW_1 = 2660;
    localparam integer PIN_ROW_2 = 5321;
    localparam integer PIN_ROW_3 = 7981;
    localparam integer BALL_RADIUS = 1088;
    localparam integer PIN_RADIUS = 610;
    localparam integer DECK_END = 198445;
    localparam integer SPEED_MIN = 225;
    localparam integer SPEED_MAX = 413;
    localparam integer MU_OIL_Q10 = 41;
    localparam integer MU_DRY_Q10 = 205;
    typedef logic signed [23:0] world_t;
    typedef struct packed {
        world_t x;
        world_t vx;
        world_t vy;
        logic signed [7:0] spin;
        logic [7:0] seed;
    } throw_params_t;
    function automatic integer pin_x(input integer index);
        case(index)
            0,4: return 0;
            1,7: return -PIN_HALF_SPACING;
            2,8: return PIN_HALF_SPACING;
            3: return -2*PIN_HALF_SPACING;
            5: return 2*PIN_HALF_SPACING;
            6: return -3*PIN_HALF_SPACING;
            default: return 3*PIN_HALF_SPACING;
        endcase
    endfunction
    function automatic integer pin_y(input integer index);
        if(index==0) return HEAD_PIN_Y;
        if(index<3) return HEAD_PIN_Y+PIN_ROW_1;
        if(index<6) return HEAD_PIN_Y+PIN_ROW_2;
        return HEAD_PIN_Y+PIN_ROW_3;
    endfunction
endpackage
