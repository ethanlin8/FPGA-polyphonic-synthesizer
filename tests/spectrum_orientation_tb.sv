`timescale 1ns/1ps

module spectrum_orientation_tb;
    logic clk = 1'b0;
    logic reset = 1'b1;
    logic signed [15:0] audio_sample;
    logic [47:0] spectrum;
    logic [9:0] draw_x = 10'd432;
    logic [9:0] draw_y;
    logic [3:0] red, green, blue;
    logic [13:0] waterfall_addr;
    logic [13:0] waterfall_white_addr;
    logic [255:0] tuning_words = 0;
    logic [55:0] velocity_words = {8{7'd127}};
    logic [7:0] voice_idle;
    logic [7:0] voice_gate = 8'd0;
    logic audio_out;
    integer phase_index;
    integer sample_count;
    integer bass_level;
    integer treble_level;
    integer band_index;
    integer band_max;
    integer active_bands;
    logic signed [15:0] tone_sample;
    logic signed [15:0] chord_sample;
    real tone_radians;
    real tone_frequency_hz;

    always #5 clk = ~clk;

    poly_synth_core synth (
        .Clk(clk),
        .Reset(reset),
        .tuning_words(tuning_words),
        .voice_notes(56'd0),
        .voice_gate(voice_gate),
        .voice_sustained(8'd0),
        .velocity_words(velocity_words),
        .voice_clear(1'b0),
        .adsr_config(32'h28991204),
        .wave_sel(2'd0),
        .echo_en(1'b0),
        .master_vol(8'd204),
        .voice_idle(voice_idle),
        .scope_sample(),
        .scope_sample_tick(),
        .spec_band(spectrum),
        .audio_peak_level(),
        .audio_out(audio_out)
    );

    piano_mapper renderer (
        .Clk(clk),
        .Reset(reset),
        .DrawX(draw_x),
        .DrawY(draw_y),
        .blank(1'b0),
        .active_keys(88'd0),
        .scope_sample(8'd128),
        .scope_previous_sample(8'd128),
        .scope_valid(1'b0),
        .wave_sel(2'd0),
        .spec_band(spectrum),
        .waterfall_data(2'b00),
        .waterfall_white_data(2'b00),
        .waterfall_valid(1'b0),
        .waterfall_wave(2'b00),
        .waterfall_wr_row(7'd0),
        .sustain_pedal(1'b0),
        .echo_en(1'b0),
        .voice_gate(8'd0),
        .adsr_config(32'h28991204),
        .firmware_status(5'd0),
        .master_vol(8'd204),
        .arp_mode(2'b00),
        .waterfall_fetch_addr(waterfall_addr),
        .waterfall_white_fetch_addr(waterfall_white_addr),
        .Red(red),
        .Green(green),
        .Blue(blue)
    );

    task automatic pulse_tone_sample(input integer phase,
                                     input real frequency_hz);
        begin
            tone_radians = 6.283185307179586 * frequency_hz * phase /
                           48828.0;
            tone_sample = $rtoi(16000.0 * $sin(tone_radians));
            wait (!synth.spec_filter_active && !synth.spec_band_active);
            @(negedge clk);
            force synth.audio_sample = tone_sample;
            force synth.envelope_sample_tick = 1'b1;
            @(posedge clk);
            #1;
            release synth.envelope_sample_tick;
            release synth.audio_sample;
        end
    endtask

    task automatic play_tone(input real frequency_hz, input integer count);
        begin
            tone_frequency_hz = frequency_hz;
            sample_count = count;
            for (phase_index = 0; phase_index < sample_count;
                 phase_index = phase_index + 1)
                pulse_tone_sample(phase_index, tone_frequency_hz);
            wait (!synth.spec_filter_active && !synth.spec_band_active);
        end
    endtask

    task automatic play_chord(input integer count);
        integer phase;
        integer sum;
        begin
            for (phase = 0; phase < count; phase = phase + 1) begin
                tone_radians = 6.283185307179586 * 65.0 * phase / 48828.0;
                sum = $rtoi(4500.0 * $sin(tone_radians));
                tone_radians = 6.283185307179586 * 329.63 * phase / 48828.0;
                sum = sum + $rtoi(4500.0 * $sin(tone_radians));
                tone_radians = 6.283185307179586 * 783.99 * phase / 48828.0;
                sum = sum + $rtoi(4500.0 * $sin(tone_radians));
                tone_radians = 6.283185307179586 * 2093.0 * phase / 48828.0;
                sum = sum + $rtoi(4500.0 * $sin(tone_radians));
                wait (!synth.spec_filter_active && !synth.spec_band_active);
                @(negedge clk);
                chord_sample = sum;
                force synth.audio_sample = chord_sample;
                force synth.envelope_sample_tick = 1'b1;
                @(posedge clk);
                #1;
                release synth.envelope_sample_tick;
                release synth.audio_sample;
            end
            wait (!synth.spec_filter_active && !synth.spec_band_active);
        end
    endtask

    task automatic check_orientation(input logic bass_expected);
        integer dominant_level;
        begin
            bass_level = spectrum[47:42];
            treble_level = spectrum[5:0];
            if (bass_level > 63 || treble_level > 63)
                $fatal(1, "Spectrum level overflowed the bar height range");
            if (bass_expected) begin
                if (bass_level <= treble_level || bass_level == 0)
                    $fatal(1, "C2 input did not dominate the bass band");
                dominant_level = bass_level;
            end else begin
                if (treble_level <= bass_level || treble_level == 0)
                    $fatal(1, "C7 input did not dominate the treble band");
                dominant_level = treble_level;
            end

            $display("Single-note spectrum: bass=%0d treble=%0d",
                     bass_level, treble_level);
            if (dominant_level < 25 || dominant_level > 35)
                $fatal(1, "Single-note bar outside 40%-55% range: %0d",
                       dominant_level);
            draw_y = 10'd215 - (dominant_level * 2) -
                     (dominant_level >> 2) + 10'd1;
            if (draw_y[2:0] == 3'd7)
                draw_y = draw_y + 10'd1;
            draw_x = bass_expected ? 10'd432 : 10'd600;
            #1;
            if ({red, green, blue} == 12'h031)
                $fatal(1, "Dominant tone was not rendered in the expected bar");

            draw_x = bass_expected ? 10'd600 : 10'd432;
            #1;
            if ({red, green, blue} != 12'h031)
                $fatal(1, "Dominant tone was rendered in the opposite bar");
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset = 1'b0;
        if (spectrum !== 48'd0)
            $fatal(1, "Spectrum analyzer did not start at silence");
        voice_gate = 8'd1;
        repeat (4) @(posedge clk);
        play_tone(65.0, 2253);
        check_orientation(1'b1);
        bass_level = spectrum[47:42];
        repeat (200001) @(posedge clk);
        if (spectrum[47:42] >= bass_level)
            $fatal(1, "Bass spectrum bar did not visibly decay");

        reset = 1'b1;
        repeat (3) @(posedge clk);
        reset = 1'b0;
        play_tone(2093.0, 276);
        check_orientation(1'b0);

        reset = 1'b1;
        repeat (3) @(posedge clk);
        reset = 1'b0;
        voice_gate = 8'h0F;
        repeat (4) @(posedge clk);
        play_chord(2253);
        band_max = 0;
        active_bands = 0;
        for (band_index = 0; band_index < 8; band_index++) begin
            if (spectrum[band_index*6 +: 6] > band_max)
                band_max = spectrum[band_index*6 +: 6];
            if (spectrum[band_index*6 +: 6] >= 16)
                active_bands = active_bands + 1;
        end
        $display("Four-note chord spectrum peak=%0d active_bands=%0d",
                 band_max, active_bands);
        if (band_max < 54 || band_max > 63 || active_bands < 2)
            $fatal(1, "Chord spectrum response was too low or saturated");

        force spectrum = {8{6'd63}};
        repeat (2) @(posedge clk);
        draw_x = 10'd432;
        draw_y = 10'd74;
        #1;
        if ({red, green, blue} != 12'hFC0)
            $fatal(1, "Full-scale bass bar did not reach the inner top edge");
        draw_y = 10'd73;
        #1;
        if ({red, green, blue} != 12'h031)
            $fatal(1, "Full-scale bar crossed the top-edge padding");
        release spectrum;

        $display("PASS: C2/C7 calibration, chord response, decay, and full-height pixels");
        $finish;
    end
endmodule
