`timescale 1ns/1ps

module mixer_attack_regression_tb;
    logic clk = 1'b0;
    logic reset = 1'b1;
    logic [255:0] tuning_words = 0;
    logic [55:0] voice_notes = 0;
    logic [7:0] voice_gate = 0;
    logic [7:0] voice_sustained = 0;
    logic [55:0] velocity_words = {8{7'd127}};
    logic [31:0] adsr_config = 32'h14990104;
    logic [1:0] wave_sel = 2'd0;
    logic [7:0] voice_idle;
    logic [7:0] scope_sample;
    logic scope_sample_tick;
    logic [47:0] spec_band;
    logic [7:0] audio_peak_level;
    logic audio_out;
    integer accent_seen [0:7];
    logic attack_completed [0:7];
    integer voice;
    integer tick;
    integer mix_level;
    integer previous_mix_level;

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
        .master_vol(8'd184),
        .voice_idle(voice_idle),
        .scope_sample(scope_sample),
        .scope_sample_tick(scope_sample_tick),
        .spec_band(spec_band),
        .audio_peak_level(audio_peak_level),
        .audio_out(audio_out)
    );

    always @(posedge clk) begin
        if (reset) begin
            for (integer index = 0; index < 8; index++)
                accent_seen[index] <= 0;
            for (integer index = 0; index < 8; index++)
                attack_completed[index] <= 1'b0;
        end else begin
            for (integer index = 0; index < 8; index++) begin
                if (dut.envelope_state[index] == 3'd2 &&
                    dut.envelope_level[index] == 16'hFFFF)
                    attack_completed[index] <= 1'b1;
                if (dut.voice_entry_accent_delay[index]) begin
                    accent_seen[index] <= accent_seen[index] + 1;
                    if (dut.voice_scaled_base[index] != 0 &&
                        $signed(dut.voice_scaled_next[index]) !=
                        ($signed(dut.voice_scaled_base[index]) +
                         ($signed(dut.voice_scaled_base[index]) >>> 1)))
                        $fatal(1, "Voice %0d entry accent is not 1.5x", index);
                end
            end
            if ($signed(dut.mix_scaled_reg) > 32767 ||
                $signed(dut.mix_scaled_reg) < -32768)
                $fatal(1, "Mixer output escaped signed 16-bit range");
        end
    end

    task automatic pulse_sample_tick;
        begin
            @(negedge clk);
            force dut.envelope_sample_tick = 1'b1;
            @(posedge clk);
            #1;
            release dut.envelope_sample_tick;
            repeat (7) @(posedge clk);
            #1;
        end
    endtask

    task automatic trigger_note(input integer voice_index,
                                input logic [6:0] midi_note,
                                input logic [31:0] phase);
        begin
            @(negedge clk);
            dut.phase_acc[voice_index] = phase;
            voice_notes[voice_index*7 +: 7] = midi_note;
            voice_gate[voice_index] = 1'b1;
        end
    endtask

    task automatic run_attack(input integer voice_index);
        begin
            for (tick = 0; tick < 196; tick++)
                pulse_sample_tick();
            repeat (8) @(posedge clk);
            if (dut.envelope_state[voice_index] != 3'd2 ||
                dut.envelope_level[voice_index] < dut.sustain_target ||
                !attack_completed[voice_index])
                $fatal(1, "Voice %0d attack incomplete: state=%0d level=%h elapsed=%0d target=%0d completed=%0d",
                       voice_index, dut.envelope_state[voice_index],
                       dut.envelope_level[voice_index],
                       dut.envelope_elapsed[voice_index], dut.attack_samples,
                       attack_completed[voice_index]);
            if (accent_seen[voice_index] == 0)
                $fatal(1, "Voice %0d never received its entry accent",
                       voice_index);
            mix_level = $signed(dut.mix_scaled_reg);
            if (mix_level <= previous_mix_level)
                $fatal(1, "Adding voice %0d reduced chord level: old=%0d new=%0d",
                       voice_index, previous_mix_level, mix_level);
            previous_mix_level = mix_level;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        reset = 1'b0;

        previous_mix_level = 0;
        trigger_note(0, 7'd60, 32'h20000000);
        run_attack(0);
        for (tick = 0; tick < 500; tick++)
            pulse_sample_tick();
        repeat (8) @(posedge clk);
        if (dut.envelope_state[0] != 3'd3 ||
            dut.voice_entry_accent[0] != 1'b0)
            $fatal(1, "Held C4 did not settle into unaccented sustain");
        previous_mix_level = $signed(dut.mix_scaled_reg);

        trigger_note(1, 7'd64, 32'h18000000);
        run_attack(1);
        trigger_note(2, 7'd67, 32'h10000000);
        run_attack(2);
        trigger_note(3, 7'd72, 32'h08000000);
        run_attack(3);

        $display("PASS: staggered C4/E4/G4/C5 accents and fixed-gain mixer rise");
        $finish;
    end
endmodule
