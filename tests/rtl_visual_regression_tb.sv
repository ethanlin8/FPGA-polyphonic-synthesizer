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
    logic [7:0] volume_control = 0;
    logic volume_audio_out;
    logic [7:0] volume_scope_sample;
    logic volume_scope_tick;
    logic [47:0] volume_spec_band;
    logic [7:0] volume_audio_peak;
    logic [23:0] arp_event = 0;
    logic arp_event_valid = 0;
    logic [1:0] arp_mode = 0;
    logic [255:0] arp_tuning;
    logic [55:0] arp_velocity;
    logic [7:0] arp_gate;
    logic [7:0] arp_sustained;
    logic arp_voice_clear;
    logic [87:0] arp_keys;
    logic [1:0] arp_wave;
    logic arp_sustain_pedal;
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
        .master_vol(8'd204),
        .arp_mode(2'b00),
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
        .master_vol(8'd204),
        .voice_idle(voice_idle),
        .scope_sample(scope_sample),
        .scope_sample_tick(scope_sample_tick),
        .spec_band(analyzer_bands),
        .audio_peak_level(),
        .audio_out(audio_out)
    );

    poly_synth_core volume_probe (
        .Clk(clk),
        .Reset(reset),
        .tuning_words(256'd0),
        .voice_gate(8'd0),
        .voice_sustained(8'd0),
        .velocity_words(56'd0),
        .voice_clear(1'b0),
        .adsr_config(adsr),
        .wave_sel(2'd0),
        .echo_en(1'b0),
        .master_vol(volume_control),
        .voice_idle(),
        .scope_sample(volume_scope_sample),
        .scope_sample_tick(volume_scope_tick),
        .spec_band(volume_spec_band),
        .audio_peak_level(volume_audio_peak),
        .audio_out(volume_audio_out)
    );

    midi_synth_engine arp_probe (
        .Clk(clk),
        .Reset(reset),
        .event_valid(arp_event_valid),
        .event_packet(arp_event),
        .arp_mode(arp_mode),
        .arp_rate_div(8'd12),
        .voice_idle(8'hFF),
        .tuning_words(arp_tuning),
        .velocity_words(arp_velocity),
        .voice_gate(arp_gate),
        .voice_sustained(arp_sustained),
        .voice_clear(arp_voice_clear),
        .hw_active_keys(arp_keys),
        .wave_sel(arp_wave),
        .sustain_pedal(arp_sustain_pedal)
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

    task automatic send_arp_event(input logic [23:0] packet);
        begin
            @(negedge clk);
            arp_event = packet;
            arp_event_valid = 1'b1;
            @(negedge clk);
            arp_event_valid = 1'b0;
            repeat (5) @(posedge clk);
        end
    endtask

    task automatic expect_arp_note(input logic [6:0] note);
        logic found;
        begin
            found = 1'b0;
            for (int wait_cycle = 0; wait_cycle < 2000 && !found;
                 wait_cycle++) begin
                @(posedge clk);
                #1;
                if (arp_probe.voice_assigned[0] &&
                    arp_probe.voice_gate[0] &&
                    arp_probe.voice_note[0] == note)
                    found = 1'b1;
            end
            if (!found)
                $fatal(1, "Arpeggiator did not reach MIDI note %0d", note);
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

        force volume_probe.audio_sample = 16'sd10000;
        force volume_probe.envelope_sample_tick = 1'b1;
        @(posedge clk);
        #1;
        if (volume_scope_sample !== 8'hA7 ||
            volume_probe.spec_sample_reg !== 16'sd10000)
            $fatal(1, "Pre-volume oscilloscope/spectrum taps changed");
        release volume_probe.envelope_sample_tick;
        repeat (9) @(posedge clk);
        #1;
        if (volume_probe.audio_sample_reg !== 16'sd0)
            $fatal(1, "Zero master volume did not mute the DAC sample");

        volume_control = 8'd128;
        force volume_probe.volume_sample_capture = 16'sd10000;
        force volume_probe.volume_sample_pending = 1'b1;
        @(posedge clk);
        #1;
        release volume_probe.volume_sample_pending;
        release volume_probe.volume_sample_capture;
        repeat (8) @(posedge clk);
        #1;
        if (volume_probe.audio_sample_reg !== 16'sd5000 ||
            volume_probe.spec_sample_reg !== 16'sd10000)
            $fatal(1, "Master volume/taps mismatch: sample=%0d scope=%h spec=%0d",
                   volume_probe.audio_sample_reg, volume_scope_sample,
                   volume_probe.spec_sample_reg);
        release volume_probe.audio_sample;

        arp_mode = 2'b01;
        repeat (3) @(posedge clk);
        send_arp_event(24'h903C64);
        send_arp_event(24'h904064);
        send_arp_event(24'h904364);
        if (arp_keys !== ((88'h1 << 39) | (88'h1 << 43) | (88'h1 << 46)))
            $fatal(1, "Arpeggiator did not retain the held chord in the key map");
        force arp_probe.ms_tick = 1'b1;
        expect_arp_note(7'd60);
        expect_arp_note(7'd64);
        expect_arp_note(7'd67);
        send_arp_event(24'h803C00);
        send_arp_event(24'h804000);
        send_arp_event(24'h804300);
        repeat (4) @(posedge clk);
        if (arp_gate[0] !== 1'b0 || arp_keys !== 88'd0)
            $fatal(1, "Arpeggiator did not silence after the chord was released");

        arp_mode = 2'b10;
        repeat (3) @(posedge clk);
        send_arp_event(24'h903C64);
        send_arp_event(24'h904064);
        send_arp_event(24'h904364);
        expect_arp_note(7'd67);
        expect_arp_note(7'd64);
        expect_arp_note(7'd60);
        send_arp_event(24'h803C00);
        send_arp_event(24'h804000);
        send_arp_event(24'h804300);
        repeat (4) @(posedge clk);
        if (arp_gate[0] !== 1'b0 || arp_keys !== 88'd0)
            $fatal(1, "Down arpeggiator did not silence after chord release");
        release arp_probe.ms_tick;

        $display("PASS: Piano/HUD, waterfall, spectrum, volume, and UP/DOWN arpeggiator");
        $finish;
    end
endmodule
