`timescale 1ns/1ps
module nunchuk_swing_tb;
    logic clk=0, rst=1, game_ce=0, valid=1, sample_tick=0, z_down=0, c_down=0;
    logic [9:0] accel_x=512, accel_y=512, accel_z=700;
    logic ready, shot_ok;
    logic [5:0] power;
    logic [2:0] spin_mode;
    logic [1:0] spin_strength;
    logic [2:0] stage;
    logic [5:0] game_power;
    logic [2:0] game_spin;
    logic z_armed;
    always #5 clk=~clk;
    nunchuk_swing dut (
        .clk(clk),.rst(rst),.game_ce(game_ce),.enable(stage==3),
        .valid(valid),.sample_tick(sample_tick),.z_down(z_down),.c_down(c_down),
        .accel_x(accel_x),.accel_y(accel_y),.accel_z(accel_z),
        .ready(ready),.shot_ok(shot_ok),.power(power),.spin_mode(spin_mode),
        .spin_strength(spin_strength)
    );
    bowling_motion game (
        .clk(clk),.rst(rst),.game_ce(game_ce),.buttons(2'b0),
        .nunchuk_valid(valid),.c_down(c_down),.z_down(z_down),
        .joy_x(8'd128),.swing_ready(ready),.swing_ok(shot_ok),
        .swing_power(power),.swing_spin(spin_mode),.swing_strength(spin_strength),
        .stage(stage),.power(game_power),.spin_mode(game_spin),.z_armed(z_armed)
    );
    task automatic frame(input int x=512,input int y=512,input int z=700,input bit packet=1);
        @(negedge clk);
        accel_x=10'(x); accel_y=10'(y); accel_z=10'(z); sample_tick=packet;
        @(negedge clk); sample_tick=0;
        @(negedge clk); game_ce=1;
        @(negedge clk); game_ce=0;
        @(negedge clk);
    endtask
    task automatic press_c;
        c_down=1; frame(); c_down=0; frame();
    endtask
    task automatic prepare;
        rst=1; z_down=0; c_down=0; valid=1; frame(); rst=0;
        frame(); frame(); press_c(); press_c(); press_c();
        if(stage!=3) $fatal(1,"aim did not enter swing stage");
        repeat(20) frame();
        // Learn a +Y forward push from rest. The game must stay in its swing stage.
        c_down=1; frame();
        repeat(5) frame(512,620,700);
        c_down=0; frame();
        if(!ready || dut.forward_axis!=1 || dut.forward_negative)
            $fatal(1,"forward-direction calibration failed");
        repeat(20) frame();
    endtask
    task automatic grip;
        z_down=1; frame(); frame();
        if(!z_armed) $fatal(1,"Z did not arm");
    endtask
    initial begin
        int weak_power, strong_power;
        // Equal-area negative motion and positive braking must never qualify.
        prepare(); grip();
        repeat(8) frame(512,392,700);
        if(shot_ok) $fatal(1,"backswing alone qualified");
        repeat(8) frame(512,632,700);
        if(shot_ok) $fatal(1,"backswing braking qualified");
        z_down=0; frame();
        if(stage!=3 || z_armed) $fatal(1,"backward-only release launched");

        // A full backswing followed by a longer forward stroke is accepted.
        grip();
        repeat(6) frame(512,412,700);
        repeat(15) frame(512,652,730);
        if(!shot_ok) $fatal(1,"real forward stroke after backswing rejected");
        z_down=0; frame(512,652,730);
        if(stage!=4) $fatal(1,"full swing did not launch");

        prepare(); grip();
        repeat(10) frame(513,511,701);
        z_down=0; frame();
        if(stage!=3 || z_armed) $fatal(1,"noise or idle release launched");
        grip();
        repeat(6) frame(512,580,730);
        if(!shot_ok || spin_mode!=0) $fatal(1,"straight swing classification");
        weak_power=power;
        z_down=0; frame(512,580,730);
        if(stage!=4 || game_power!=weak_power || game.vz!=56+2*weak_power)
            $fatal(1,"swing release power not latched");
        repeat(3) frame(50,100,100);
        if(game_power!=weak_power) $fatal(1,"motion after release changed power");

        prepare(); grip();
        repeat(6) frame(512,740,790);
        strong_power=power;
        if(!shot_ok || strong_power<=weak_power || strong_power>60) $fatal(1,"power response not monotonic");

        prepare(); grip();
        repeat(8) frame(400,610,740);
        if(!shot_ok || spin_mode!=3 || spin_strength!=3) $fatal(1,"left swing");
        z_down=0; frame(400,610,740);
        if(stage!=4 || game_spin!=3 || game.spin_strength!=3) $fatal(1,"left spin not latched");

        prepare(); grip();
        repeat(8) frame(570,600,730);
        if(!shot_ok || spin_mode!=4 || spin_strength!=2) $fatal(1,"medium right swing");

        prepare(); grip();
        repeat(4) frame(512,650,760);
        repeat(30) frame();
        z_down=0; frame();
        if(stage!=3) $fatal(1,"stale swing launched");

        prepare(); grip();
        frame(512,700,800);
        repeat(185) frame(512,700,800);
        z_down=0; frame();
        if(stage!=3) $fatal(1,"timed out grip launched");

        prepare(); grip();
        repeat(5) frame(512,700,800);
        // Disconnect and reconnect entirely between frame ticks.
        valid=0; @(negedge clk); valid=1;
        z_down=0; frame();
        if(stage!=3 || ready) $fatal(1,"reconnect synthesized a release");

        prepare(); grip();
        repeat(4) frame(512,700,800);
        repeat(5) frame(512,700,800,0);
        z_down=0; frame(512,700,800,0);
        if(stage!=3 || ready || shot_ok) $fatal(1,"frozen packet stream launched");
        // Exclude the backswing from shot power.
        prepare(); grip();
        repeat(5) frame(512,312,700);
        repeat(18) frame(512,612,700);
        if(!shot_ok || power>=60) $fatal(1,"backswing peak contaminated power");
        // Late lateral motion must override an earlier opposite sideways movement.
        prepare(); grip();
        repeat(6) frame(400,652,730);
        repeat(5) frame(580,652,730);
        if(!shot_ok || spin_mode!=4) $fatal(1,"spin was taken from old peak");

        // Direction calibration can learn a reversed Z axis.
        prepare();
        c_down=1; frame();
        repeat(5) frame(512,512,580);
        c_down=0; frame();
        if(!ready || dut.forward_axis!=2 || !dut.forward_negative)
            $fatal(1,"negative Z forward calibration failed");
        repeat(20) frame();
        grip();
        repeat(8) frame(512,512,580);
        if(!shot_ok) $fatal(1,"learned negative axis rejected a forward stroke");
        // Extreme sustained acceleration must invalidate, even if the bounded
        // integrator subsequently crosses zero while braking.
        prepare(); grip();
        repeat(20) frame(512,0,700);
        repeat(40) frame(512,1023,700);
        if(shot_ok || !dut.velocity_overflow) $fatal(1,"integration saturation accepted a throw");
        z_down=0; frame();
        if(stage!=3) $fatal(1,"overflow release launched");
        $display("PASS direction calibration, backswing/braking rejection, full swings, power, recent spin, expiry, disconnect");
        $finish;
    end
endmodule

