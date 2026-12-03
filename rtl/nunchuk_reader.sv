// AI-assisted RTL. Report format: WiiBrew Nunchuck and Adafruit CircuitPython WiiChuck.
module nunchuk_reader #(
    parameter integer QUARTER_CYCLES = 63,
    parameter integer DELAY_TICKS = 800,
    parameter integer TIMEOUT_TICKS = 800
) (
    input logic clk, rst,
    inout wire sda, scl,
    output logic valid, sample_tick,
    output logic c_down, z_down,
    output logic [7:0] joy_x,
    output logic [9:0] accel_x, accel_y, accel_z
);
    // I2C lines are released for high. The adapter supplies the pull-ups.
    logic sda_low, scl_low;
    assign sda = sda_low ? 1'b0 : 1'bz;
    assign scl = scl_low ? 1'b0 : 1'bz;
    (* ASYNC_REG="TRUE" *) logic [1:0] sda_sync, scl_sync;
    logic [$clog2(QUARTER_CYCLES+1)-1:0] divider;
    logic [15:0] wait_ticks, timeout_ticks;
    logic [1:0] transaction;
    logic [2:0] byte_index, bit_index;
    logic [7:0] received;
    logic [7:0] packet [0:5];
    logic failed;
    typedef enum logic [3:0] {WAIT_BUS, START, BIT_LOW, BIT_RISE, BIT_SAMPLE,
        BIT_FALL, STOP_LOW, STOP_RISE, STOP_RELEASE, STOP_DONE} bus_state_t;
    bus_state_t state;

    wire receiving = transaction == 3 && byte_index != 0;
    logic ack_phase;
    logic [7:0] transmit;
    always_comb begin
        if (byte_index == 0) transmit = transaction == 3 ? 8'hA5 : 8'hA4;
        else if (byte_index == 1) begin
            case (transaction)
                0: transmit = 8'hF0;
                1: transmit = 8'hFB;
                default: transmit = 8'h00;
            endcase
        end else transmit = transaction == 0 ? 8'h55 : 8'h00;
    end

    wire waiting_for_high = (state == BIT_SAMPLE || state == STOP_RELEASE) && !scl_sync[1];
    always_ff @(posedge clk) begin
        if (rst) begin
            sda_sync <= '1;
            scl_sync <= '1;
        end else begin
            sda_sync <= {sda_sync[0],sda};
            scl_sync <= {scl_sync[0],scl};
        end
    end

    always_ff @(posedge clk) begin
        sample_tick <= 0;
        if (rst) begin
            divider <= 0; wait_ticks <= DELAY_TICKS; timeout_ticks <= 0;
            transaction <= 0; byte_index <= 0; bit_index <= 7;
            received <= 0; failed <= 0; ack_phase <= 0;
            sda_low <= 0; scl_low <= 0; state <= WAIT_BUS;
            valid <= 0; c_down <= 0; z_down <= 0; joy_x <= 128; accel_x <= 0; accel_y <= 0; accel_z <= 0;
        end else if (divider != QUARTER_CYCLES-1) divider <= divider+1'b1;
        else begin
            divider <= 0;
            if (waiting_for_high && timeout_ticks < TIMEOUT_TICKS)
                timeout_ticks <= timeout_ticks+1'b1;
            else begin
                timeout_ticks <= 0;
                if (waiting_for_high) begin
                    sda_low <= 0; scl_low <= 0; valid <= 0;
                    transaction <= 0; wait_ticks <= DELAY_TICKS; state <= WAIT_BUS;
                end else case (state)
                    WAIT_BUS: begin
                        if (wait_ticks != 0) wait_ticks <= wait_ticks-1'b1;
                        else if (sda_sync[1] && scl_sync[1]) begin
                            sda_low <= 1; state <= START;
                            byte_index <= 0; bit_index <= 7; ack_phase <= 0; failed <= 0;
                        end else begin
                            valid <= 0; transaction <= 0; wait_ticks <= DELAY_TICKS;
                        end
                    end
                    START: begin scl_low <= 1; state <= BIT_LOW; end
                    BIT_LOW: begin
                        if (ack_phase) sda_low <= receiving && byte_index != 6;
                        else sda_low <= !receiving && !transmit[bit_index];
                        state <= BIT_RISE;
                    end
                    BIT_RISE: begin scl_low <= 0; state <= BIT_SAMPLE; end
                    BIT_SAMPLE: begin
                        if (ack_phase && !receiving && sda_sync[1]) failed <= 1;
                        if (!ack_phase && receiving) received[bit_index] <= sda_sync[1];
                        state <= BIT_FALL;
                    end
                    BIT_FALL: begin
                        scl_low <= 1;
                        state <= BIT_LOW;
                        if (!ack_phase) begin
                            if (bit_index == 0) ack_phase <= 1;
                            else bit_index <= bit_index-1'b1;
                        end else begin
                            if (receiving) packet[byte_index-1'b1] <= received;
                            if (failed || (transaction < 2 && byte_index == 2) ||
                                (transaction == 2 && byte_index == 1) || byte_index == 6)
                                state <= STOP_LOW;
                            else begin
                                byte_index <= byte_index+1'b1; bit_index <= 7; ack_phase <= 0;
                            end
                        end
                    end
                    STOP_LOW: begin sda_low <= 1; state <= STOP_RISE; end
                    STOP_RISE: begin scl_low <= 0; state <= STOP_RELEASE; end
                    STOP_RELEASE: begin sda_low <= 0; state <= STOP_DONE; end
                    STOP_DONE: begin
                        wait_ticks <= DELAY_TICKS;
                        state <= WAIT_BUS;
                        if (failed) begin transaction <= 0; valid <= 0; end
                        else if (transaction == 3) begin
                            transaction <= 2;
                            valid <= 1;
                            sample_tick <= 1;
                            joy_x <= packet[0];
                            // Nunchuk reports C and Z as active-low bits.
                            c_down <= ~packet[5][1];
                            z_down <= ~packet[5][0];
                            accel_x <= {packet[2],packet[5][3:2]};
                            accel_y <= {packet[3],packet[5][5:4]};
                            accel_z <= {packet[4],packet[5][7:6]};
                        end else transaction <= transaction+1'b1;
                    end
                    default: begin state <= WAIT_BUS; sda_low <= 0; scl_low <= 0; end
                endcase
            end
        end
    end
endmodule

