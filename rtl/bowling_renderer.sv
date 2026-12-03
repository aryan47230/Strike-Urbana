// AI-assisted Strike-Urbana RTL. Original procedural bitmap assets are baked offline.
module bowling_renderer #(
    parameter ASSET_DIR = "C:/Users/aryan/ECE385Final/assets/"
) (
    input logic clk, nunchuk_valid, z_armed, swing_ready, swing_ok,
    input logic [9:0] draw_x, draw_y,
    input logic [2:0] stage, spin_mode, swing_phase,
    input logic [4:0] angle,
    input logic [5:0] power, score, score_two,
    input logic cpu_mode, player_two,
    input logic [1:0] cpu_level,
    input logic [1:0] frame_no,
    input logic second_ball, gutter,
    input logic [3:0] shot_pins,
    input logic signed [9:0] lane_x,
    input logic [8:0] depth,
    input logic [1:0] ball_pose,
    input logic [9:0] standing,
    input logic [19:0] pin_poses,
    input logic [69:0] pin_slide_x, pin_slide_z,
    input logic [9:0] pin_mirror,
    input logic [2:0] gutter_drop,
    output logic [3:0] red, green, blue
);
    (* rom_style="block" *) logic [7:0] alley [0:76799];
    logic [11:0] palette [0:255];
    (* rom_style="block" *) logic [11:0] ball [0:16383];
    (* rom_style="block" *) logic [11:0] pin [0:4095];
    logic [7:0] glyph [0:479];
    initial begin
        $readmemh({ASSET_DIR,"alley.mem"},alley);
        $readmemh({ASSET_DIR,"alley_palette.mem"},palette);
        $readmemh({ASSET_DIR,"ball.mem"},ball);
        $readmemh({ASSET_DIR,"pin.mem"},pin);
        $readmemh({ASSET_DIR,"glyph.mem"},glyph);
    end

    function automatic integer rack_x(input integer i);
        case (i)
            0,4: return 160;
            1,7: return 154;
            2,8: return 166;
            3: return 148;
            5: return 172;
            6: return 142;
            default: return 178;
        endcase
    endfunction
    function automatic integer rack_y(input integer i);
        if (i == 0) return 65;
        if (i < 3) return 60;
        if (i < 6) return 57;
        return 52;
    endfunction
    function automatic integer map_x(input integer i);
        case (i)
            0,4: return 47;
            1,7: return 37;
            2,8: return 57;
            3: return 27;
            5: return 67;
            6: return 17;
            default: return 77;
        endcase
    endfunction
    function automatic integer map_y(input integer i);
        if (i == 0) return 83;
        if (i < 3) return 70;
        if (i < 6) return 57;
        return 44;
    endfunction
    function automatic logic [5:0] glyph_id(input logic [7:0] c);
        if (c >= "0" && c <= "9") return 6'(c-"0");
        if (c >= "A" && c <= "Z") return 6'(c-"A"+8'd10);
        if (c == "-") return 37;
        if (c == "!") return 38;
        return 36;
    endfunction

    logic [16:0] alley_addr;
    logic [13:0] ball_addr;
    logic [11:0] pin_addr;
    logic [8:0] glyph_addr;
    logic [2:0] glyph_bit;
    logic [7:0] alley_index;
    logic [11:0] ball_rgb, pin_rgb, overlay, overlay_q;
    logic ball_enable, ball_enable_q, pin_enable, pin_enable_q;
    logic overlay_enable, overlay_enable_q, glyph_enable, glyph_visible;
    logic [127:0] message_text;
    logic [7:0] character;
    logic [5:0] char_id;
    logic [6:0] text_offset;
    logic [3:0] text_row;
    logic [1:0] band;
    logic signed [10:0] x, y, bx, by, dx, dy, arrow_row, arrow_center;
    logic signed [17:0] projection, arrow_offset;
    logic [6:0] scale;
    logic signed [10:0] pin_local_x [0:9], pin_local_y [0:9];
    logic signed [10:0] pin_src_x [0:9];
    logic [1:0] pin_pose [0:9];
    logic [5:0] meter;
    logic [7:0] tens, ones;
    logic [5:0] displayed_score;
    logic [127:0] menu_line, level_text, result_text;

    always_comb begin
        x = $signed({2'b00,draw_x[9:1]});
        y = $signed({2'b00,draw_y[9:1]});
        alley_addr = (17'(y) << 8) + (17'(y) << 6) + 17'(x);
        scale = 7'd64 - {2'b0,depth[8:4]};
        projection = lane_x * $signed({1'b0,scale});
        bx = 11'sd160 + 11'(projection >>> 6);
        by = 11'sd208 - $signed({3'b0,depth[8:1]}) +
             $signed({6'b0,depth[8:4]}) + $signed({7'b0,depth[8:5]}) + $signed({8'b0,gutter_drop});
        dx = x - bx;
        dy = y - by;
        band = depth < 85 ? 0 : depth < 175 ? 1 : depth < 275 ? 2 : 3;
        ball_enable = stage <= 4 && dx >= -16 && dx < 16 && dy >= -16 && dy < 16;
        ball_addr = {band,ball_pose,5'(dy+16),5'(dx+16)};
        pin_enable = 0;
        pin_addr = 0;
        // Select a single sprite sample per pixel. Order places the head pin in front.
        for (int i=9; i>=0; i--) begin
            pin_local_x[i] = x - 11'(rack_x(i)) - ((11'($signed(pin_slide_x[7*i +: 7])) * 11'sd5) >>> 5);
            pin_local_y[i] = y - 11'(rack_y(i)) + (11'($signed(pin_slide_z[7*i +: 7])) >>> 3);
            pin_src_x[i] = pin_mirror[i] ? -pin_local_x[i]-1 : pin_local_x[i];
            pin_pose[i] = pin_poses[2*i +: 2];
            // Fit each pose's box to the atlas while limiting transparent overlap.
            if ((pin_pose[i] == 0 && pin_src_x[i] >= -5  && pin_src_x[i] <= 4  && pin_local_y[i] >= -13 && pin_local_y[i] <= 14) ||
                (pin_pose[i] == 1 && pin_src_x[i] >= -9  && pin_src_x[i] <= 6  && pin_local_y[i] >= -13 && pin_local_y[i] <= 13) ||
                (pin_pose[i] == 2 && pin_src_x[i] >= -12 && pin_src_x[i] <= 10 && pin_local_y[i] >= -9  && pin_local_y[i] <= 9) ||
                (pin_pose[i] == 3 && pin_src_x[i] >= -15 && pin_src_x[i] <= 14 && pin_local_y[i] >= -5  && pin_local_y[i] <= 5)) begin
                pin_enable = 1;
                pin_addr = {pin_pose[i],5'(pin_local_y[i]+16),5'(pin_src_x[i]+16)};
            end
        end

        overlay = 0;
        overlay_enable = 0;
        arrow_row = by-y-12;
        arrow_offset = arrow_row * ($signed({1'b0,angle})-6'sd15);
        arrow_center = bx + 11'(arrow_offset >>> 4);
        if (stage <= 3 && arrow_row >= 0 && arrow_row <= 29 &&
            x >= arrow_center-(arrow_row > 22 ? 11'sd30-arrow_row : 11'sd1) &&
            x <= arrow_center+(arrow_row > 22 ? 11'sd30-arrow_row : 11'sd1)) begin
            overlay_enable = 1; overlay = 12'h6fa;
        end
        if (x >= 295 && x <= 303 && y >= 126 && y <= 186) begin
            meter = 6'(186-y);
            overlay_enable = 1;
            overlay = {meter[5:2],4'd15-meter[5:2],4'd1};
            if (meter > power) overlay = {1'b0,meter[5:3],(4'd7-{1'b0,meter[5:3]}),4'd1};
            if (meter == power) overlay = 12'hfff;
        end else meter = 0;
        if (x >= 12 && x <= 19 && y >= 125+11*spin_mode && y <= 130+11*spin_mode) begin
            overlay_enable = 1; overlay = 12'h5ed;
        end
        if (draw_y >= 452 && draw_y <= 454 && stage <= 4 && 5'(x / 64) == {2'b0,stage}) begin
            overlay_enable = 1; overlay = 12'h5ed;
        end

        character = " ";
        glyph_enable = 0;
        glyph_bit = 0;
        text_offset = 0;
        text_row = 0;
        displayed_score = y < 83 ? score : score_two;
        tens = displayed_score >= 30 ? "3" : displayed_score >= 20 ? "2" : displayed_score >= 10 ? "1" : "0";
        ones = 8'(displayed_score) - ((tens-8'd48)*8'd10) + 8'd48;
        case (cpu_level)
            0: level_text = "CPU EASY        ";
            1: level_text = "CPU MEDIUM      ";
            default: level_text = "CPU HARD        ";
        endcase
        if (score == score_two) result_text = "DRAW C FOR MENU ";
        else if (score > score_two) result_text = "P1 WINS C MENU  ";
        else if (cpu_mode) result_text = "CPU WINS C MENU ";
        else result_text = "P2 WINS C MENU  ";
        for (int i=0; i<10; i++) begin
            if (x >= 11'(map_x(i)-8) && x < 11'(map_x(i)+8) && y >= 11'(map_y(i)-6) && y < 11'(map_y(i)+6)) begin
                overlay_enable = 1;
                overlay = standing[i] ? 12'h284 : 12'h343;
                glyph_enable = 1;
                text_row = 4'(y-11'(map_y(i))+6);
                if (i == 9) begin
                    character = x < 11'(map_x(i)) ? "1" : "0";
                    glyph_bit = 3'(x-11'(map_x(i)));
                end else begin
                    character = 8'(i+49);
                    glyph_bit = 3'(x-11'(map_x(i))+4);
                    glyph_enable = x >= 11'(map_x(i)-4) && x < 11'(map_x(i)+4);
                end
            end
        end
        if (x >= 284 && x < 300) begin
            glyph_bit = 3'(x-284);
            if (y >= 30 && y < 42 && x < 292) begin
                glyph_enable=1; text_row=4'(y-30); character="0"+{6'd0,frame_no};
            end
            if (y >= 47 && y < 59 && x < 292) begin
                glyph_enable=1; text_row=4'(y-47); character=second_ball ? "2" : "1";
            end
        end
        // Replace the baked score label and add the second player's total below it.
        if (x >= 228 && x < 315 && y >= 61 && y < 99) begin
            overlay_enable = 1;
            overlay = 12'h123;
            glyph_enable = 0;
            if (x >= 236 && x < 300 && ((y >= 64 && y < 76) || (y >= 83 && y < 95))) begin
                glyph_enable = 1;
                glyph_bit = 3'(x-236);
                text_row = y < 83 ? 4'(y-64) : 4'(y-83);
                if (x >= 284) character = x < 292 ? tens : ones;
                else if (x < 244) character = y >= 83 && cpu_mode ? "C" : "P";
                else if (x < 252) character = y < 83 ? "1" : cpu_mode ? "P" : "2";
                else if (x < 260) character = y >= 83 && cpu_mode ? "U" : " ";
                else if (x < 268 && ((y < 83 && !player_two) || (y >= 83 && player_two))) character = "-";
                else character = " ";
            end
        end
        case (stage)
            0: message_text = cpu_mode && player_two ? level_text : nunchuk_valid ? "MOVE STICK X C  " : "CONNECT NUNCHUK ";
            1: message_text = nunchuk_valid ? "STICK X AIM C   " : "CONNECT NUNCHUK ";
            2: message_text = "C TO LOCK SPIN  ";
            3: message_text = !nunchuk_valid ? "CONNECT NUNCHUK " : swing_phase==0 ? "HOLD STILL Z UP " :
                swing_phase==1 ? "C PUSH FORWARD  " :
                swing_phase==7 ? "RELEASE C       " :
                z_armed ? (swing_ok ? "RELEASE Z NOW   " : swing_phase==6 ? "RETRY RELEASE Z " : "SWING FORWARD   ") : "HOLD Z AND SWING";
            4: message_text = gutter && shot_pins == 0 ? "GUTTER BALL     " :
                              cpu_mode && player_two ? "CPU BALL IN PLAY" : "BALL IN PLAY    ";
            5: begin
                if (gutter && shot_pins == 0) message_text = cpu_mode && player_two ? "GUTTER BALL     " : "GUTTER BALL C   ";
                else if (!second_ball && shot_pins == 10) message_text = cpu_mode && player_two ? "CPU STRIKE!     " : "STRIKE! C NEXT  ";
                else if (shot_pins == 0) message_text = cpu_mode && player_two ? "CPU MISS        " : "MISS C NEXT     ";
                else message_text = cpu_mode && player_two ? "CPU RESULT      " : "C FOR NEXT BALL ";
            end
            default: message_text = result_text;
        endcase
        if (x >= 96 && x < 224 && y >= 95 && y < 107) begin
            overlay_enable = 1; overlay = 12'h124;
            glyph_enable = 1;
            text_offset = 7'(x-96);
            character = message_text[127-{text_offset[6:3],3'b000} -: 8];
            glyph_bit = text_offset[2:0];
            text_row = 4'(y-95);
        end
        menu_line = "                ";
        if (stage == 7 && x >= 68 && x < 252 && y >= 91 && y < 200) begin
            overlay_enable = 1;
            overlay = (x < 70 || x >= 250 || y < 93 || y >= 198) ? 12'h58a : 12'h123;
            glyph_enable = 0;
            if (x >= 96 && x < 224) begin
                if (y >= 102 && y < 114) begin menu_line = "SELECT GAME MODE"; text_row = 4'(y-102); glyph_enable = 1; end
                if (y >= 128 && y < 140) begin menu_line = cpu_mode ? "PLAYER VS CPU   " : "PLAYER VS PLAYER"; text_row = 4'(y-128); glyph_enable = 1; end
                if (y >= 145 && y < 157) begin menu_line = cpu_mode ? level_text : "LOCAL TWO PLAYER"; text_row = 4'(y-145); glyph_enable = 1; end
                if (y >= 165 && y < 177) begin menu_line = "BTN1 BTN2 SELECT"; text_row = 4'(y-165); glyph_enable = 1; end
                if (y >= 182 && y < 194) begin menu_line = nunchuk_valid ? "C TO START      " : "CONNECT NUNCHUK "; text_row = 4'(y-182); glyph_enable = 1; end
                text_offset = 7'(x-96);
                character = menu_line[127-{text_offset[6:3],3'b000} -: 8];
                glyph_bit = text_offset[2:0];
            end
        end
        char_id = glyph_id(character);
        glyph_addr = ({3'b0,char_id} << 3) + ({3'b0,char_id} << 2) + {5'b0,text_row};
    end

    always_ff @(posedge clk) begin
        alley_index <= alley[alley_addr];
        ball_rgb <= ball[ball_addr];
        pin_rgb <= pin[pin_addr];
        ball_enable_q <= ball_enable;
        pin_enable_q <= pin_enable;
        overlay_q <= overlay;
        overlay_enable_q <= overlay_enable;
        glyph_visible <= glyph_enable && glyph[glyph_addr][7-glyph_bit];
    end
    always_comb begin
        {red,green,blue} = palette[alley_index];
        if (pin_enable_q && pin_rgb != 0) {red,green,blue} = pin_rgb;
        if (ball_enable_q && ball_rgb != 0) {red,green,blue} = ball_rgb;
        if (overlay_enable_q) {red,green,blue} = overlay_q;
        if (glyph_visible) {red,green,blue} = 12'hffd;
    end
endmodule



