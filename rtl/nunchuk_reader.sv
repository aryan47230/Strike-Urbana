// Strike-Urbana Wii Nunchuk I2C reader. Report format: WiiBrew Nunchuck and Adafruit CircuitPython WiiChuck.
// Rewritten by the team from an AI-assisted draft.
module nunchuk_reader #(
    parameter integer QUARTER_CYCLES   = 63,
    parameter integer DELAY_TICKS      = 800,
    parameter integer TIMEOUT_TICKS    = 800,
    parameter integer POLL_TICKS       = 2000,
    parameter integer REQUEST_TICKS    = 80,
    parameter integer BUTTON_REPORTS   = 3,
    parameter integer BAD_REPORT_LIMIT = 3,
    parameter integer STALE_TICKS      = 40000
) (
    input logic clk, rst,
    inout wire sda, scl,
    output logic valid, sample_tick,
    output logic c_down, z_down,
    output logic [7:0] joy_x, joy_y,
    output logic [15:0] packet_errors,
    output logic [9:0] accel_x, accel_y, accel_z
);

    localparam integer DIV_WIDTH = $clog2(QUARTER_CYCLES + 1);

    typedef enum logic [1:0] {
        INIT_FIRST,
        INIT_SECOND,
        REQUEST_DATA,
        READ_DATA
    } operation_t;

    typedef enum logic [3:0] {
        IDLE,
        BEGIN_TRANSFER,
        SET_DATA,
        RELEASE_CLOCK,
        CAPTURE_DATA,
        LOWER_CLOCK,
        PREPARE_STOP,
        RAISE_STOP_CLOCK,
        RELEASE_DATA,
        COMPLETE
    } phase_t;

    operation_t operation;
    phase_t phase;

    logic drive_data;
    logic drive_clock;

    assign sda = drive_data  ? 1'b0 : 1'bz;
    assign scl = drive_clock ? 1'b0 : 1'bz;

    (* ASYNC_REG = "TRUE" *) logic [1:0] bus_meta;
    (* ASYNC_REG = "TRUE" *) logic [1:0] bus_stable;

    wire data_in  = bus_stable[0];
    wire clock_in = bus_stable[1];

    always_ff @(posedge clk) begin
        if (rst) begin
            bus_meta   <= 2'b11;
            bus_stable <= 2'b11;
        end else begin
            bus_meta   <= {scl, sda};
            bus_stable <= bus_meta;
        end
    end

    logic [DIV_WIDTH-1:0] cycle_counter;

    wire quarter_enable = (cycle_counter == QUARTER_CYCLES - 1);

    always_ff @(posedge clk) begin
        if (rst)
            cycle_counter <= '0;
        else if (quarter_enable)
            cycle_counter <= '0;
        else
            cycle_counter <= cycle_counter + 1'b1;
    end

    logic [15:0] startup_timer;
    logic [15:0] stretch_timer;
    logic [15:0] poll_timer;
    logic [15:0] freshness_timer;

    logic [2:0] byte_number;
    logic [3:0] symbol_number;

    logic [7:0] rx_buffer;
    logic [7:0] report [0:5];

    logic nack_detected;
    logic [7:0] invalid_count;

    logic [1:0] pending_buttons;
    logic [7:0] stable_count;

    wire read_payload = (operation == READ_DATA) &&
                        (byte_number != 0);

    wire acknowledge_slot = (symbol_number == 8);

    wire clock_stretched =
        ((phase == CAPTURE_DATA) ||
         (phase == RELEASE_DATA)) && !clock_in;

    wire [1:0] decoded_buttons = ~report[5][1:0];

    wire invalid_report =
        {report[2], report[3], report[4], report[5]}
        == 32'hFFFFFFFF;

    logic [7:0] outgoing_byte;
    logic [2:0] final_byte;

    always_comb begin
        outgoing_byte = 8'h00;
        final_byte = 3'd2;

        case (operation)

            INIT_FIRST: begin
                case (byte_number)
                    3'd0: outgoing_byte = 8'hA4;
                    3'd1: outgoing_byte = 8'hF0;
                    default: outgoing_byte = 8'h55;
                endcase
            end

            INIT_SECOND: begin
                case (byte_number)
                    3'd0: outgoing_byte = 8'hA4;
                    3'd1: outgoing_byte = 8'hFB;
                    default: outgoing_byte = 8'h00;
                endcase
            end

            REQUEST_DATA: begin
                final_byte = 3'd1;

                if (byte_number == 0)
                    outgoing_byte = 8'hA4;
            end

            READ_DATA: begin
                final_byte = 3'd6;

                if (byte_number == 0)
                    outgoing_byte = 8'hA5;
            end

            default: begin
                outgoing_byte = 8'h00;
                final_byte = 3'd2;
            end

        endcase
    end

    function automatic logic [15:0] increment_error(
        input logic [15:0] previous
    );
        if (&previous)
            increment_error = previous;
        else
            increment_error = previous + 16'd1;
    endfunction

    always_ff @(posedge clk) begin

        sample_tick <= 1'b0;

        if (rst) begin

            operation       <= INIT_FIRST;
            phase           <= IDLE;

            startup_timer   <= DELAY_TICKS;
            stretch_timer   <= 0;
            poll_timer      <= 0;
            freshness_timer <= 0;

            byte_number     <= 0;
            symbol_number   <= 0;
            rx_buffer       <= 0;

            drive_data      <= 0;
            drive_clock     <= 0;
            nack_detected   <= 0;

            invalid_count   <= 0;
            packet_errors   <= 0;

            pending_buttons <= 0;
            stable_count    <= 0;

            valid           <= 0;
            c_down          <= 0;
            z_down          <= 0;

            joy_x           <= 8'd128;
            joy_y           <= 8'd128;

            accel_x         <= 0;
            accel_y         <= 0;
            accel_z         <= 0;

        end else if (quarter_enable) begin

            // Maintain polling and sample freshness timers.
            if (poll_timer != 0)
                poll_timer <= poll_timer - 1'b1;

            if (freshness_timer < STALE_TICKS) begin
                freshness_timer <= freshness_timer + 1'b1;
            end else begin
                valid        <= 1'b0;
                stable_count <= 0;
            end

            // Clock stretching takes priority over bus progression.
            if (clock_stretched) begin

                if (stretch_timer < TIMEOUT_TICKS) begin
                    stretch_timer <= stretch_timer + 1'b1;
                end else begin

                    stretch_timer <= 0;
                    startup_timer <= DELAY_TICKS;

                    drive_data    <= 0;
                    drive_clock   <= 0;

                    operation     <= INIT_FIRST;
                    phase         <= IDLE;

                    valid         <= 0;
                    stable_count  <= 0;

                    packet_errors <= increment_error(packet_errors);

                end

            end else begin

                stretch_timer <= 0;

                case (phase)

                    IDLE: begin

                        if (startup_timer != 0) begin

                            startup_timer <= startup_timer - 1'b1;

                        end else if ((operation != REQUEST_DATA) ||
                                     (poll_timer == 0)) begin

                            if (data_in && clock_in) begin

                                drive_data    <= 1'b1;
                                phase         <= BEGIN_TRANSFER;

                                byte_number   <= 0;
                                symbol_number <= 0;
                                nack_detected <= 0;

                                if (operation == REQUEST_DATA)
                                    poll_timer <= POLL_TICKS;

                            end else begin

                                operation     <= INIT_FIRST;
                                startup_timer <= DELAY_TICKS;

                                valid         <= 0;
                                stable_count  <= 0;

                            end
                        end
                    end

                    BEGIN_TRANSFER: begin
                        drive_clock <= 1'b1;
                        phase       <= SET_DATA;
                    end

                    SET_DATA: begin

                        case ({acknowledge_slot, read_payload})

                            2'b00:
                                drive_data <=
                                    ~outgoing_byte[7-symbol_number];

                            2'b01:
                                drive_data <= 1'b0;

                            2'b10:
                                drive_data <= 1'b0;

                            2'b11:
                                drive_data <= (byte_number != 6);

                            default:
                                drive_data <= 1'bx;

                        endcase

                        phase <= RELEASE_CLOCK;

                    end

                    RELEASE_CLOCK: begin
                        drive_clock <= 1'b0;
                        phase       <= CAPTURE_DATA;
                    end

                    CAPTURE_DATA: begin

                        if (acknowledge_slot) begin

                            if (!read_payload && data_in)
                                nack_detected <= 1'b1;

                        end else if (read_payload) begin

                            rx_buffer[7-symbol_number] <= data_in;

                        end

                        phase <= LOWER_CLOCK;

                    end

                    LOWER_CLOCK: begin

                        drive_clock <= 1'b1;
                        phase       <= SET_DATA;

                        if (symbol_number < 8) begin

                            symbol_number <= symbol_number + 1'b1;

                        end else begin

                            if (read_payload)
                                report[byte_number-1'b1] <= rx_buffer;

                            if (nack_detected ||
                                (byte_number == final_byte)) begin

                                phase <= PREPARE_STOP;

                            end else begin

                                byte_number   <= byte_number + 1'b1;
                                symbol_number <= 0;

                            end

                        end
                    end

                    PREPARE_STOP: begin
                        drive_data <= 1'b1;
                        phase      <= RAISE_STOP_CLOCK;
                    end

                    RAISE_STOP_CLOCK: begin
                        drive_clock <= 1'b0;
                        phase       <= RELEASE_DATA;
                    end

                    RELEASE_DATA: begin
                        drive_data <= 1'b0;
                        phase      <= COMPLETE;
                    end

                    COMPLETE: begin

                        phase         <= IDLE;
                        startup_timer <= DELAY_TICKS;

                        if (nack_detected) begin

                            operation     <= INIT_FIRST;
                            valid         <= 0;
                            stable_count  <= 0;

                            packet_errors <= increment_error(
                                packet_errors
                            );

                        end else begin

                            case (operation)

                                INIT_FIRST: begin
                                    operation <= INIT_SECOND;
                                end

                                INIT_SECOND: begin
                                    operation <= REQUEST_DATA;
                                end

                                REQUEST_DATA: begin
                                    operation     <= READ_DATA;
                                    startup_timer <= REQUEST_TICKS;
                                end

                                READ_DATA: begin

                                    startup_timer <= 0;
                                    operation     <= REQUEST_DATA;

                                    if (invalid_report) begin

                                        stable_count <= 0;

                                        packet_errors <= increment_error(
                                            packet_errors
                                        );

                                        if (invalid_count >=
                                            BAD_REPORT_LIMIT - 1) begin

                                            operation     <= INIT_FIRST;
                                            valid         <= 0;
                                            invalid_count <= 0;
                                            startup_timer <= DELAY_TICKS;

                                        end else begin

                                            invalid_count <=
                                                invalid_count + 1'b1;

                                        end

                                    end else begin

                                        invalid_count   <= 0;
                                        freshness_timer <= 0;

                                        valid       <= 1'b1;
                                        sample_tick <= 1'b1;

                                        {joy_x, joy_y} <= {
                                            report[0],
                                            report[1]
                                        };

                                        {accel_x, accel_y, accel_z} <= {
                                            report[2], report[5][3:2],
                                            report[3], report[5][5:4],
                                            report[4], report[5][7:6]
                                        };

                                        if (BUTTON_REPORTS == 1) begin

                                            {c_down, z_down} <=
                                                decoded_buttons;

                                        end else if (
                                            (stable_count == 0) ||
                                            (pending_buttons !=
                                             decoded_buttons)
                                        ) begin

                                            pending_buttons <=
                                                decoded_buttons;

                                            stable_count <= 8'd1;

                                        end else if (
                                            stable_count < BUTTON_REPORTS
                                        ) begin

                                            stable_count <=
                                                stable_count + 1'b1;

                                            if (stable_count >=
                                                BUTTON_REPORTS - 1)
                                                {c_down, z_down} <=
                                                    pending_buttons;

                                        end
                                    end
                                end

                                default: begin
                                    operation <= INIT_FIRST;
                                end

                            endcase
                        end
                    end

                    default: begin
                        phase       <= IDLE;
                        drive_data  <= 0;
                        drive_clock <= 0;
                    end

                endcase
            end
        end
    end

endmodule
