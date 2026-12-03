`timescale 1ns/1ps

module audio_profile_regression_tb;
    logic clk = 1'b0;
    logic reset = 1'b1;
    logic [255:0] tuning_words = {8{32'h00200000}};
    logic [55:0] voice_notes = {8{7'd60}};
    logic [7:0] voice_gate = 8'd0;
    logic [7:0] voice_sustained = 8'd0;
    logic [55:0] velocity_words = {8{7'd127}};
    logic [31:0] adsr_config = 32'hFFFF0101;
    logic [1:0] wave_sel = 2'd0;
    logic [47:0] spec_band;
    logic [7:0] voice_idle;
    logic [7:0] scope_sample;
    logic scope_sample_tick;
    logic [7:0] audio_peak_level;
    logic [7:0] master_vol = 8'd255;
    logic audio_out;
    integer voice_index;
    integer preset_index;
    integer volume_index;
    integer attack_ticks;
    integer decay_ticks;
    integer release_ticks;
    integer decay_expected;
    integer release_expected;
    integer raw_peak;
    integer scaled_peak;
    integer mix_peak;
    integer final_peak;
    integer piano_raw_peak;
    integer piano_scaled_peak;
    integer piano_mix_peak;
    integer piano_final_peak;
    integer sample_value;
    integer magnitude;
    integer loop_index;
    integer subcycle;
    integer clip_seen;
    longint unsigned square_sum;
    real square_sum_real;
    real waveform_rms [0:3];
    real sine_reference_rms;
    real piano_ratio;

    always #5 clk = ~clk;

    poly_synth_core dut (
        .Clk(clk),
        .Reset(reset),
        .tuning_words(tuning_words),
        .voice_notes(voice_notes),
        .voice_gate(voice_gate),
        .voice_sustained(voice_sustained),
        .velocity_words(velocity_words),
        .voice_clear(1'b0),
        .adsr_config(adsr_config),
        .wave_sel(wave_sel),
        .echo_en(1'b0),
        .master_vol(master_vol),
        .voice_idle(voice_idle),
        .scope_sample(scope_sample),
        .scope_sample_tick(scope_sample_tick),
        .spec_band(spec_band),
        .audio_peak_level(audio_peak_level),
        .audio_out(audio_out)
    );

    task automatic collect_audio_sample;
        begin
            sample_value = $signed(dut.voice_wave[0]);
            magnitude = (sample_value < 0) ? -sample_value : sample_value;
            if (magnitude > raw_peak)
                raw_peak = magnitude;
            sample_value = $signed(dut.voice_scaled[0]);
            magnitude = (sample_value < 0) ? -sample_value : sample_value;
            if (magnitude > scaled_peak)
                scaled_peak = magnitude;
            sample_value = $signed(dut.dac_sample);
            magnitude = (sample_value < 0) ? -sample_value : sample_value;
            if (magnitude > mix_peak)
                mix_peak = magnitude;
            if (sample_value > 32767 || sample_value < -32768)
                clip_seen = 1;
            sample_value = $signed(dut.audio_sample_reg);
            magnitude = (sample_value < 0) ? -sample_value : sample_value;
            if (magnitude > final_peak)
                final_peak = magnitude;
            if (magnitude > 26000)
                clip_seen = 1;
            if ($signed(dut.mix_scaled_reg) > 32767 ||
                $signed(dut.mix_scaled_reg) < -32768)
                clip_seen = 1;
            if (($signed(dut.mix_attenuated_next) > 32767 &&
                 $signed(dut.mix_scaled_next) != 32767) ||
                ($signed(dut.mix_attenuated_next) < -32768 &&
                 $signed(dut.mix_scaled_next) != -32768))
                clip_seen = 1;
            if (dut.x_clamped < 16'd6768 || dut.x_clamped > 16'd58768)
                clip_seen = 1;
            if ($signed(dut.mix_attenuated_next) !==
                ($signed(dut.mix_sum_next) >>> 1))
                clip_seen = 1;
            sample_value = $signed(dut.voice_wave[0]);
            square_sum = square_sum + (sample_value * sample_value);
            square_sum_real = square_sum_real +
                              (sample_value * sample_value * 1.0);
        end
    endtask

    task automatic measure_waveform(input logic [1:0] preset,
                                    output integer peak,
                                    output integer scaled,
                                    output integer mixer,
                                    output integer final_value,
                                    output real rms);
        begin
            @(negedge clk);
            wave_sel = preset;
            for (voice_index = 0; voice_index < 8; voice_index++)
                dut.phase_acc[voice_index] = 32'd0;
            repeat (8) @(posedge clk);
            raw_peak = 0;
            scaled_peak = 0;
            mix_peak = 0;
            final_peak = 0;
            clip_seen = 0;
            square_sum = 0;
            square_sum_real = 0.0;
            for (loop_index = 0; loop_index < 256; loop_index++) begin
                @(negedge clk);
                force dut.envelope_sample_tick = 1'b1;
                @(posedge clk);
                #1;
                release dut.envelope_sample_tick;
                collect_audio_sample();
                for (subcycle = 1; subcycle < 8; subcycle++) begin
                    @(posedge clk);
                    #1;
                    collect_audio_sample();
                end
            end
            peak = raw_peak;
            scaled = scaled_peak;
            mixer = mix_peak;
            final_value = final_peak;
            rms = $sqrt(square_sum_real / 2048.0);
            if (clip_seen != 0)
                $fatal(1, "Preset %0d clipped the mixer or master-volume output",
                       preset);
            if (peak < 31000 || peak > 32768)
                $fatal(1, "Preset %0d single-voice peak out of range: %0d",
                       preset, peak);
            if (scaled < 29000 || scaled > 32768)
                $fatal(1, "Preset %0d velocity/envelope peak out of range: %0d",
                       preset, scaled);
            if (mixer < 4500 || mixer > 32768)
                $fatal(1, "Preset %0d eight-voice mix out of range: %0d",
                       preset, mixer);
            if (final_value < 4000 || final_value > 26000)
                $fatal(1, "Preset %0d master-volume output out of range: %0d",
                       preset, final_value);
        end
    endtask

    task automatic measure_polyphony(input logic [7:0] gate_mask,
                                     input logic [7:0] volume);
        integer sample_index;
        integer output_peak;
        begin
            reset = 1'b1;
            voice_gate = 8'd0;
            master_vol = volume;
            wave_sel = 2'd0;
            adsr_config = 32'hFFFF0101;
            repeat (3) @(posedge clk);
            reset = 1'b0;
            @(negedge clk);
            voice_gate = gate_mask;

            for (sample_index = 0; sample_index < 64; sample_index++) begin
                @(negedge clk);
                force dut.envelope_sample_tick = 1'b1;
                @(posedge clk);
                #1;
                release dut.envelope_sample_tick;
                repeat (7) @(posedge clk);
            end

            output_peak = 0;
            for (sample_index = 0; sample_index < 128; sample_index++) begin
                @(negedge clk);
                force dut.envelope_sample_tick = 1'b1;
                @(posedge clk);
                #1;
                release dut.envelope_sample_tick;
                repeat (7) @(posedge clk);
                sample_value = $signed(dut.audio_sample_reg);
                magnitude = (sample_value < 0) ? -sample_value : sample_value;
                if (magnitude > output_peak)
                    output_peak = magnitude;
                if (magnitude > 26000 ||
                    dut.x_clamped < 16'd6768 ||
                    dut.x_clamped > 16'd58768)
                    $fatal(1, "%0d-voice output exceeded the DAC linear range at volume %0d",
                           (gate_mask == 8'h0F) ? 4 : 8, volume);
            end
            if (output_peak == 0)
                $fatal(1, "%0d-voice chord produced no audio",
                       (gate_mask == 8'h0F) ? 4 : 8);
            $display("PASS: %0d voices at volume %0d, DAC peak=%0d",
                     (gate_mask == 8'h0F) ? 4 : 8, volume, output_peak);
        end
    endtask

    task automatic reset_for_envelope(input logic [31:0] config_value,
                                      input logic [1:0] preset,
                                      input logic [6:0] note);
        begin
            reset = 1'b1;
            voice_gate = 8'd0;
            adsr_config = config_value;
            wave_sel = preset;
            voice_notes = {8{note}};
            repeat (3) @(posedge clk);
            reset = 1'b0;
            @(negedge clk);
            force dut.envelope_sample_tick = 1'b1;
        end
    endtask

    task automatic start_note_and_count_attack(input integer expected_ticks);
        begin
            @(negedge clk);
            voice_gate[0] = 1'b1;
            @(posedge clk);
            #1;
            attack_ticks = 0;
            while (dut.envelope_state[0] != 3'd2 &&
                   attack_ticks < expected_ticks + 4) begin
                @(posedge clk);
                #1;
                attack_ticks = attack_ticks + 1;
            end
            if (dut.envelope_state[0] != 3'd2 ||
                attack_ticks != expected_ticks)
                $fatal(1, "Attack duration mismatch: expected %0d, got %0d",
                       expected_ticks, attack_ticks);
        end
    endtask

    task automatic count_decay(input integer expected_ticks,
                               input logic [15:0] expected_sustain);
        begin
            decay_ticks = 0;
            while (dut.envelope_state[0] == 3'd2 &&
                   decay_ticks < expected_ticks + 4) begin
                @(posedge clk);
                #1;
                decay_ticks = decay_ticks + 1;
            end
            if (dut.envelope_state[0] != 3'd3 ||
                decay_ticks != expected_ticks ||
                dut.envelope_level[0] != expected_sustain)
                $fatal(1, "Decay mismatch: expected %0d ticks, got %0d, state=%0d level=%h",
                       expected_ticks, decay_ticks,
                       dut.envelope_state[0], dut.envelope_level[0]);
        end
    endtask

    task automatic count_release(input integer expected_ticks);
        begin
            @(negedge clk);
            voice_gate[0] = 1'b0;
            @(posedge clk);
            #1;
            if (dut.envelope_state[0] != 3'd4)
                $fatal(1, "Note-off did not enter the release stage");
            release_ticks = 0;
            while (dut.envelope_state[0] == 3'd4 &&
                   release_ticks < expected_ticks + 4) begin
                @(posedge clk);
                #1;
                release_ticks = release_ticks + 1;
            end
            if (dut.envelope_state[0] != 3'd0 ||
                release_ticks != expected_ticks ||
                dut.envelope_level[0] != 16'd0)
                $fatal(1, "Release mismatch: expected %0d ticks, got %0d, state=%0d level=%h",
                       expected_ticks, release_ticks,
                       dut.envelope_state[0], dut.envelope_level[0]);
            release dut.envelope_sample_tick;
        end
    endtask

    task automatic verify_synth_adsr(input logic [1:0] preset);
        begin
            reset_for_envelope(32'h14991204, preset, 7'd60);
            start_note_and_count_attack(196);
            if (dut.step_divisor[0] != 18'd8789)
                $fatal(1, "Synth decay divisor is not 180 ms");
            count_decay(8789, 16'h9999);
            count_release(9766);
        end
    endtask

    task automatic verify_piano_pitch_duration(input logic [6:0] note,
                                               input integer expected_ticks);
        begin
            reset_for_envelope(32'h2800B40B, 2'd3, note);
            start_note_and_count_attack(539);
            if (dut.step_divisor[0] != expected_ticks)
                $fatal(1, "Piano pitch tracking mismatch for note %0d: expected %0d, got %0d",
                       note, expected_ticks, dut.step_divisor[0]);
            release dut.envelope_sample_tick;
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset = 1'b0;
        voice_gate = 8'hFF;
        repeat (60) begin
            @(negedge clk);
            force dut.envelope_sample_tick = 1'b1;
            @(posedge clk);
            #1;
            release dut.envelope_sample_tick;
            repeat (7) @(posedge clk);
        end
        if (dut.envelope_level[0] != 16'hFFFF ||
            dut.envelope_state[0] != 3'd3)
            $fatal(1, "Test voices did not reach full-level sustain");

        for (volume_index = 0; volume_index < 2; volume_index++) begin
            master_vol = (volume_index == 0) ? 8'd184 : 8'd255;
            for (preset_index = 0; preset_index < 4; preset_index++) begin
                measure_waveform(preset_index[1:0], raw_peak, scaled_peak,
                                 mix_peak, final_peak,
                                 waveform_rms[preset_index]);
                $display("PASS: volume=%0d preset=%0d peak=%0d rms=%0f 8-voice=%0d DAC=%0d",
                         master_vol, preset_index, raw_peak,
                         waveform_rms[preset_index], mix_peak, final_peak);
            end
        end
        sine_reference_rms = waveform_rms[0];
        piano_ratio = waveform_rms[3] / sine_reference_rms;
        if (piano_ratio < 0.85 || piano_ratio > 1.15)
            $fatal(1, "Piano RMS is not normalized to sine: ratio=%f",
                   piano_ratio);
        measure_polyphony(8'h0F, 8'd184);
        measure_polyphony(8'h0F, 8'd255);
        measure_polyphony(8'hFF, 8'd184);
        measure_polyphony(8'hFF, 8'd255);
        verify_synth_adsr(2'd0);
        verify_synth_adsr(2'd1);
        verify_synth_adsr(2'd2);

        reset_for_envelope(32'h2800B40B, 2'd3, 7'd60);
        start_note_and_count_attack(539);
        if (dut.step_divisor[0] != 18'd87891)
            $fatal(1, "Piano decay divisor is not 1.8 seconds");
        count_decay(87891, 16'd0);

        reset_for_envelope(32'h2800B40B, 2'd3, 7'd60);
        start_note_and_count_attack(539);
        if (dut.step_divisor[0] != 18'd87891)
            $fatal(1, "Piano decay divisor changed before note-off");
        count_release(19531);
        verify_piano_pitch_duration(7'd48, 131836);
        verify_piano_pitch_duration(7'd96, 60426);

        $display("PASS: unclipped four-preset audio, exact envelopes, Piano tracking");
        $finish;
    end
endmodule
