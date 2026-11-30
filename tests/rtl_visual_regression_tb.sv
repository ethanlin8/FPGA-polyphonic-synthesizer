module rtl_visual_regression_tb;
    logic clk = 1'b0;
    logic reset = 1'b1;
    logic [9:0] draw_x = 0;
    logic [9:0] draw_y = 0;
    logic [13:0] fetch_addr;
    logic [13:0] white_fetch_addr;
    logic [1:0] data_q = 0;
    logic [1:0] white_data_q = 0;
    logic [1:0] wave_q = 2'd3;
    logic valid_q = 1'b1;
    logic [3:0] red, green, blue;
    logic [1:0] waveform = 2'd3;
    logic [47:0] spectrum = 0;
    logic [31:0] adsr = 32'h23006E0B;
    logic [255:0] tuning_words = 0;
    logic [7:0] envelope_gate = 0;
    logic [7:0] envelope_sustained = 0;
    logic [55:0] velocity_words = {8{7'd127}};
    logic [7:0] voice_idle;
    logic [7:0] scope_sample;
    logic scope_sample_tick;
    logic [47:0] analyzer_bands;
    logic audio_out;
    logic [1:0] ram [0:16383];
    logic [15:0] envelope_level_after_1000;
    integer i;

    always #5 clk = ~clk;

    always_ff @(posedge clk) begin
        data_q <= ram[fetch_addr];
        white_data_q <= ram[white_fetch_addr];
    end

    piano_mapper dut (
        .Clk(clk),
        .Reset(reset),
        .DrawX(draw_x),
        .DrawY(draw_y),
        .blank(1'b0),
        .active_keys(88'd0),
        .scope_sample(8'd128),
        .scope_previous_sample(8'd128),
        .scope_valid(1'b0),
        .wave_sel(waveform),
        .spec_band(spectrum),
        .waterfall_data(data_q),
        .waterfall_white_data(white_data_q),
        .waterfall_valid(valid_q),
        .waterfall_wave(wave_q),
        .waterfall_wr_row(7'd6),
        .sustain_pedal(1'b0),
        .echo_en(1'b0),
        .voice_gate(8'd0),
        .adsr_config(adsr),
        .firmware_status(5'd0),
        .waterfall_fetch_addr(fetch_addr),
        .waterfall_white_fetch_addr(white_fetch_addr),
        .Red(red),
        .Green(green),
        .Blue(blue)
    );

    poly_synth_core envelope_probe (
        .Clk(clk),
        .Reset(reset),
        .tuning_words(tuning_words),
        .voice_gate(envelope_gate),
        .voice_sustained(envelope_sustained),
        .velocity_words(velocity_words),
        .voice_clear(1'b0),
        .adsr_config(adsr),
        .wave_sel(2'd3),
        .echo_en(1'b0),
        .voice_idle(voice_idle),
        .scope_sample(scope_sample),
        .scope_sample_tick(scope_sample_tick),
        .spec_band(analyzer_bands),
        .audio_out(audio_out)
    );

    task automatic expect_rgb(input logic [11:0] expected,
                              input string message);
        begin
            #1;
            if ({red, green, blue} !== expected)
                $fatal(1, "%s: expected %h got %h", message, expected,
                       {red, green, blue});
        end
    endtask

    initial begin
        for (i = 0; i < 16384; i++)
            ram[i] = 2'b00;
        ram[{7'd6, 7'd39}] = 2'b01;
        ram[{7'd5, 7'd39}] = 2'b01;
        ram[{7'd7, 7'd39}] = 2'b01;
        repeat (2) @(posedge clk);
        reset = 1'b0;

        draw_x = 10'd287;
        draw_y = 10'd359;
        @(posedge clk);
        expect_rgb(12'hFC0, "Piano ribbon lower edge");

        draw_y = 10'd232;
        @(posedge clk);
        expect_rgb(12'hFC0, "Piano ribbon upper edge");

        draw_x = 10'd291;
        draw_y = 10'd358;
        @(posedge clk);
        #1;
        if (data_q !== 2'b00 || white_data_q !== 2'b01)
            $fatal(1, "Expected inactive sharp over active white-key history");
        expect_rgb(12'hFC0, "White ribbon through inactive sharp");

        ram[{7'd5, 7'd40}] = 2'b10;
        @(posedge clk);
        expect_rgb(12'h4FF, "Active sharp above white ribbon");

        draw_x = 10'd7;
        draw_y = 10'd250;
        @(posedge clk);
        expect_rgb(12'h010, "Inactive waterfall lane background");

        dut.peak_hold[0] = 6'd1;
        draw_x = 10'd428;
        draw_y = 10'd213;
        expect_rgb(12'h031, "Silent spectrum band hides peak cap");
        dut.peak_hold[0] = 6'd0;

        draw_x = 10'd264;
        draw_y = 10'd22;
        expect_rgb(12'h4A8, "Piano attack HUD bar");
        draw_y = 10'd29;
        expect_rgb(12'h4A8, "Piano decay HUD bar");
        draw_y = 10'd36;
        #1;
        if ({red, green, blue} === 12'h4A8)
            $fatal(1, "Zero-sustain Piano HUD bar is not empty");
        draw_y = 10'd43;
        expect_rgb(12'h4A8, "Piano release HUD bar");

        force envelope_probe.envelope_sample_tick = 1'b1;
        @(negedge clk);
        envelope_gate[0] = 1'b1;
        wait (envelope_probe.envelope_state[0] == 3'd2);
        #1;
        if (envelope_probe.envelope_level[0] !== 16'hFFFF)
            $fatal(1, "Piano envelope did not reach its decay peak");
        repeat (1000) @(posedge clk);
        #1;
        envelope_level_after_1000 = envelope_probe.envelope_level[0];
        if ((envelope_level_after_1000 >= 16'hFFFF) ||
            (envelope_level_after_1000 == 0) ||
            ((16'hFFFF - envelope_level_after_1000) > 16'd10000))
            $fatal(1, "Piano envelope decay was not smooth under a held key");
        repeat (54000) @(posedge clk);
        #1;
        if ((envelope_probe.envelope_state[0] !== 3'd3) ||
            (envelope_probe.envelope_level[0] !== 16'd0) ||
            (envelope_gate[0] !== 1'b1))
            $fatal(1, "Piano envelope did not decay to silence with the key held");
        release envelope_probe.envelope_sample_tick;

        $display("PASS: Piano ADSR decay/HUD, solid waterfall ribbons, and idle spectrum");
        $finish;
    end
endmodule
