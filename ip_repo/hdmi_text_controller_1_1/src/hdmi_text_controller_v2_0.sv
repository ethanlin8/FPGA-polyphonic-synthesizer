//Provided HDMI_Text_controller_v1_0 for HDMI AXI4 IP 
//Fall 2024 Distribution

//Modified 3/10/24 by Zuofu
//Updated 11/18/24 by Zuofu


`timescale 1 ns / 1 ps

module hdmi_text_controller_v2_0 #
(
    // Parameters of Axi Slave Bus Interface S00_AXI
    // Modify parameters as necessary for access of full VRAM range

    parameter integer C_AXI_DATA_WIDTH	= 32,
    parameter integer C_AXI_ADDR_WIDTH	= 16 // 12 bits are needed for 604 registers with 4 bytes per register
)
(
    // Users to add ports here
    
    output logic hdmi_clk_n,
    output logic hdmi_clk_p,
    output logic [2:0] hdmi_tx_n,
    output logic [2:0] hdmi_tx_p,
    output logic audio_out,
    output logic [7:0] hex_segA,
    output logic [3:0] hex_gridA,
    output logic [7:0] hex_segB,
    output logic [3:0] hex_gridB,
    output logic [2:0] rgb0,
    output logic [2:0] rgb1,

    // User ports ends
    // Do not modify the ports beyond this line


    // Ports of Axi Slave Bus Interface AXI
    input logic  axi_aclk,
    input logic  axi_aresetn,
    input logic [C_AXI_ADDR_WIDTH-1 : 0] axi_awaddr,
    input logic [2 : 0] axi_awprot,
    input logic  axi_awvalid,
    output logic  axi_awready,
    input logic [C_AXI_DATA_WIDTH-1 : 0] axi_wdata,
    input logic [(C_AXI_DATA_WIDTH/8)-1 : 0] axi_wstrb,
    input logic  axi_wvalid,
    output logic  axi_wready,
    output logic [1 : 0] axi_bresp,
    output logic  axi_bvalid,
    input logic  axi_bready,
    input logic [C_AXI_ADDR_WIDTH-1 : 0] axi_araddr,
    input logic [2 : 0] axi_arprot,
    input logic  axi_arvalid,
    output logic  axi_arready,
    output logic [C_AXI_DATA_WIDTH-1 : 0] axi_rdata,
    output logic [1 : 0] axi_rresp,
    output logic  axi_rvalid,
    input logic  axi_rready
);

//additional logic variables as necessary to support VGA, and HDMI modules.
    logic clk_25MHz, clk_125MHz, clk, clk_100MHz;
    logic locked;
    logic [9:0] drawX, drawY;

    logic hsync, vsync, vde;
    logic [3:0] red, green, blue;
    logic Clk;
    logic reset_ah;
    logic [10:0] bram_addr;
    logic [C_AXI_DATA_WIDTH-1:0] doutb;
    logic [C_AXI_DATA_WIDTH-1:0] palette_regs [8];
    // AXI control state crosses from the 100 MHz engine clock into the 25 MHz
    // pixel domain through paired ASYNC_REG flops before it affects scanout.
    logic [63:0] active_keys;
    (* ASYNC_REG = "TRUE" *) logic [63:0] active_keys_sync1;
    (* ASYNC_REG = "TRUE" *) logic [63:0] active_keys_sync2;
    (* ASYNC_REG = "TRUE" *) logic [87:0] hw_active_keys_sync1;
    (* ASYNC_REG = "TRUE" *) logic [87:0] hw_active_keys_sync2;
    (* ASYNC_REG = "TRUE" *) logic [7:0] voice_gate_sync1;
    (* ASYNC_REG = "TRUE" *) logic [7:0] voice_gate_sync2;
    (* ASYNC_REG = "TRUE" *) logic [1:0] wave_sel_sync1;
    (* ASYNC_REG = "TRUE" *) logic [1:0] wave_sel_sync2;
    (* ASYNC_REG = "TRUE" *) logic [31:0] adsr_config_sync1;
    (* ASYNC_REG = "TRUE" *) logic [31:0] adsr_config_sync2;
    (* ASYNC_REG = "TRUE" *) logic [4:0] firmware_status_sync1;
    (* ASYNC_REG = "TRUE" *) logic [4:0] firmware_status_sync2;
    (* ASYNC_REG = "TRUE" *) logic [1:0] effect_status_sync1;
    (* ASYNC_REG = "TRUE" *) logic [1:0] effect_status_sync2;
    (* ASYNC_REG = "TRUE" *) logic [47:0] spec_band_sync1;
    (* ASYNC_REG = "TRUE" *) logic [47:0] spec_band_sync2;
    (* ASYNC_REG = "TRUE" *) logic [7:0] master_vol_sync1;
    (* ASYNC_REG = "TRUE" *) logic [7:0] master_vol_sync2;
    (* ASYNC_REG = "TRUE" *) logic [1:0] arp_mode_sync1;
    (* ASYNC_REG = "TRUE" *) logic [1:0] arp_mode_sync2;
    logic [87:0] display_active_keys;
    logic [255:0] tuning_words;
    logic [7:0] voice_gate;
    logic [1:0] wave_sel;
    logic wave_override_enable;
    logic echo_en;
    logic midi_event_valid;
    logic [23:0] midi_event_packet;
    logic [31:0] adsr_config;
    logic [255:0] engine_tuning_words;
    logic [55:0] velocity_words;
    logic [55:0] engine_voice_notes;
    logic [7:0] engine_voice_gate;
    logic [7:0] voice_sustained;
    logic voice_clear;
    logic [7:0] voice_idle;
    logic [87:0] hw_active_keys;
    logic [1:0] engine_wave_sel;
    logic [1:0] selected_wave;
    logic [4:0] firmware_status;
    logic [7:0] master_vol;
    logic [1:0] arp_mode;
    logic [7:0] arp_rate_div;
    logic sustain_pedal;
    logic [7:0] scope_sample;
    logic scope_sample_tick;
    (* ram_style = "block" *) logic [7:0] scope_ram [0:511];
    logic [8:0] scope_write_index;
    logic [8:0] scope_read_addr;
    logic [8:0] scope_auto_trigger_count;
    logic [7:0] scope_previous_sample_100;
    logic scope_capture_active;
    logic scope_valid_frame;
    (* ASYNC_REG = "TRUE" *) logic scope_valid_sync1;
    (* ASYNC_REG = "TRUE" *) logic scope_valid_sync2;
    logic [7:0] scope_read_sample;
    logic [7:0] scope_previous_read_sample;
    logic [47:0] analyzer_spec_band;
    logic [7:0] audio_peak_level;
    logic [47:0] spec_band_snapshot;
    logic frame_tick;
    logic vertical_blank;
    logic [13:0] waterfall_fetch_addr;
    logic [13:0] waterfall_white_fetch_addr;
    logic [6:0] waterfall_wr_row;
    logic [6:0] waterfall_sweep_index;
    logic waterfall_sweep_active;
    logic [87:0] waterfall_key_snapshot;
    logic [1:0] waterfall_wave_snapshot;
    logic [127:0] waterfall_row_valid;
    logic [1:0] waterfall_row_wave [0:127];
    logic [1:0] waterfall_read_data;
    logic [1:0] waterfall_white_read_data;
    logic waterfall_read_valid;
    logic [1:0] waterfall_read_wave;
    logic [10:0] scope_scaled_x;
    (* ram_style = "block" *) logic [1:0] waterfall_ram [0:16383];
    logic [6:0] note_scan_index;
    logic [87:0] note_scan_shift;
    logic [6:0] note_scan_highest;
    logic note_scan_any;
    logic [6:0] highest_active_note;
    logic highest_note_valid;
    logic [16:0] seg_scan_divider;
    logic [1:0] seg_scan_digit;
    logic [8:0] led_pwm_divider;
    logic [7:0] led_pwm_phase;
    logic [7:0] led_r_level;
    logic [7:0] led_g_level;
    logic [7:0] led_b_level;
    logic [4:0] segment_code;
    logic segment_sharp;
    logic [3:0] current_octave;

    // The seven-segment note display scans the highest active MIDI key so a
    // chord has a stable, useful single-note indicator.
    function automatic logic [4:0] note_letter_code(input logic [6:0] note);
        case (note % 12)
            0, 1: note_letter_code = 5'd11;
            2, 3: note_letter_code = 5'd12;
            4: note_letter_code = 5'd13;
            5, 6: note_letter_code = 5'd14;
            7, 8: note_letter_code = 5'd15;
            9, 10: note_letter_code = 5'd16;
            default: note_letter_code = 5'd17;
        endcase
    endfunction

    function automatic logic note_is_sharp(input logic [6:0] note);
        case (note % 12)
            1, 3, 6, 8, 10: note_is_sharp = 1'b1;
            default: note_is_sharp = 1'b0;
        endcase
    endfunction

    function automatic logic [7:0] seven_segment(input logic [4:0] symbol);
        case (symbol)
            0: seven_segment = 8'hC0;
            1: seven_segment = 8'hF9;
            2: seven_segment = 8'hA4;
            3: seven_segment = 8'hB0;
            4: seven_segment = 8'h99;
            5: seven_segment = 8'h92;
            6: seven_segment = 8'h82;
            7: seven_segment = 8'hF8;
            8: seven_segment = 8'h80;
            9: seven_segment = 8'h90;
            10: seven_segment = 8'hBF;
            11: seven_segment = 8'hC6;
            12: seven_segment = 8'hA1;
            13: seven_segment = 8'h86;
            14: seven_segment = 8'h8E;
            15: seven_segment = 8'hC2;
            16: seven_segment = 8'h88;
            17: seven_segment = 8'h83;
            18: seven_segment = 8'h89;
            default: seven_segment = 8'hFF;
        endcase
    endfunction

    initial begin
        for (integer init_idx = 0; init_idx < 16384; init_idx++)
            waterfall_ram[init_idx] = 2'b00;
    end

    assign bram_addr = 11'b0;
    assign display_active_keys = hw_active_keys_sync2 |
                                 {24'b0, active_keys_sync2};
    assign selected_wave = wave_override_enable ? wave_sel : engine_wave_sel;
    assign frame_tick = (drawX == 10'd0) && (drawY == 10'd480);
    assign vertical_blank = (drawY >= 10'd480);
    
    assign Clk = axi_aclk;
    assign reset_ah = ~axi_aresetn;

    always_comb begin
        if ((drawX >= 10'd24) && (drawX <= 10'd407)) begin
            scope_scaled_x = ({1'b0, drawX} - 11'd24) << 2;
            scope_read_addr = scope_scaled_x / 11'd3;
        end else begin
            scope_scaled_x = 0;
            scope_read_addr = 0;
        end
    end

    // Two-stage synchronizers contain metastability at the pixel-clock
    // boundary; the spectrum snapshot updates only once at frame start.
    always_ff @(posedge clk_25MHz) begin
        if (reset_ah) begin
            active_keys_sync1 <= 0;
            active_keys_sync2 <= 0;
            hw_active_keys_sync1 <= 0;
            hw_active_keys_sync2 <= 0;
            voice_gate_sync1 <= 0;
            voice_gate_sync2 <= 0;
            wave_sel_sync1 <= 2'b01;
            wave_sel_sync2 <= 2'b01;
            adsr_config_sync1 <= 32'h28991204;
            adsr_config_sync2 <= 32'h28991204;
            firmware_status_sync1 <= 0;
            firmware_status_sync2 <= 0;
            effect_status_sync1 <= 0;
            effect_status_sync2 <= 0;
            spec_band_sync1 <= 0;
            spec_band_sync2 <= 0;
            master_vol_sync1 <= 8'd184;
            master_vol_sync2 <= 8'd184;
            arp_mode_sync1 <= 0;
            arp_mode_sync2 <= 0;
            spec_band_snapshot <= 0;
            scope_valid_sync1 <= 0;
            scope_valid_sync2 <= 0;
        end else begin
            active_keys_sync1 <= active_keys;
            active_keys_sync2 <= active_keys_sync1;
            hw_active_keys_sync1 <= hw_active_keys;
            hw_active_keys_sync2 <= hw_active_keys_sync1;
            voice_gate_sync1 <= engine_voice_gate;
            voice_gate_sync2 <= voice_gate_sync1;
            wave_sel_sync1 <= selected_wave;
            wave_sel_sync2 <= wave_sel_sync1;
            adsr_config_sync1 <= adsr_config;
            adsr_config_sync2 <= adsr_config_sync1;
            firmware_status_sync1 <= firmware_status;
            firmware_status_sync2 <= firmware_status_sync1;
            effect_status_sync1 <= {echo_en, sustain_pedal};
            effect_status_sync2 <= effect_status_sync1;
            spec_band_sync1 <= analyzer_spec_band;
            spec_band_sync2 <= spec_band_sync1;
            master_vol_sync1 <= master_vol;
            master_vol_sync2 <= master_vol_sync1;
            arp_mode_sync1 <= arp_mode;
            arp_mode_sync2 <= arp_mode_sync1;
            if (frame_tick)
                spec_band_snapshot <= spec_band_sync2;
            scope_valid_sync1 <= scope_valid_frame;
            scope_valid_sync2 <= scope_valid_sync1;
        end
    end

    // Scan the 88-key mask a bit per system cycle rather than building a
    // wide priority encoder into the display path.
    always_ff @(posedge axi_aclk) begin
            if (reset_ah) begin
                note_scan_index <= 0;
                note_scan_shift <= 0;
                note_scan_highest <= 7'd21;
                note_scan_any <= 0;
                highest_active_note <= 7'd21;
                highest_note_valid <= 0;
                seg_scan_divider <= 0;
                seg_scan_digit <= 0;
                led_pwm_divider <= 0;
                led_pwm_phase <= 0;
            end else begin
                if (note_scan_index == 7'd0) begin
                    note_scan_shift <= {1'b0, hw_active_keys[87:1]};
                    if (hw_active_keys[0]) begin
                        note_scan_any <= 1;
                        note_scan_highest <= 7'd21;
                    end
                end else begin
                    note_scan_shift <= {1'b0, note_scan_shift[87:1]};
                    if (note_scan_shift[0]) begin
                        note_scan_any <= 1;
                        note_scan_highest <= note_scan_index + 7'd21;
                    end
                end
                if (note_scan_index == 7'd87) begin
                    highest_note_valid <= note_scan_any ||
                                          note_scan_shift[0];
                    if (note_scan_shift[0])
                        highest_active_note <= 7'd108;
                    else if (note_scan_any)
                        highest_active_note <= note_scan_highest;
                    note_scan_index <= 0;
                    note_scan_highest <= 7'd21;
                    note_scan_any <= 0;
                end else begin
                    note_scan_index <= note_scan_index + 1'b1;
                end

                if (seg_scan_divider == 17'd99999) begin
                    seg_scan_divider <= 0;
                    seg_scan_digit <=
                        (seg_scan_digit == 2'd2) ? 2'd0 :
                        seg_scan_digit + 1'b1;
                end else begin
                    seg_scan_divider <= seg_scan_divider + 1'b1;
                end

                if (led_pwm_divider == 9'd389) begin
                    led_pwm_divider <= 0;
                    led_pwm_phase <= led_pwm_phase + 1'b1;
                end else begin
                    led_pwm_divider <= led_pwm_divider + 1'b1;
                end
            end
        end

    // Three multiplexed digits show note letter, optional sharp, and octave.
    // RGB LED levels encode the selected waveform and measured output peak.
    always_comb begin
            segment_code = 5'd10;
            segment_sharp = 0;
            current_octave = 0;
            if (highest_note_valid) begin
                segment_code = note_letter_code(highest_active_note);
                segment_sharp = note_is_sharp(highest_active_note);
                current_octave = (highest_active_note / 12) - 1'b1;
            end

            hex_gridA = 4'b1111;
            hex_segA = 8'hFF;
            hex_gridB = 4'b1111;
            hex_segB = 8'hFF;
            case (seg_scan_digit)
                2'd0: begin
                    hex_gridA = 4'b1110;
                    hex_segA = highest_note_valid ?
                               seven_segment(segment_code) :
                               seven_segment(5'd10);
                end
                2'd1: begin
                    hex_gridA = 4'b1101;
                    if (highest_note_valid && segment_sharp)
                        hex_segA = seven_segment(5'd18);
                    else if (!highest_note_valid)
                        hex_segA = seven_segment(5'd10);
                end
                default: begin
                    hex_gridA = 4'b1011;
                    hex_segA = highest_note_valid ?
                               seven_segment({1'b0, current_octave}) :
                               seven_segment(5'd10);
                end
            endcase

            case (selected_wave)
                2'd0: begin
                    led_r_level = 0;
                    led_g_level = audio_peak_level;
                    led_b_level = audio_peak_level;
                end
                2'd1: begin
                    led_r_level = audio_peak_level;
                    led_g_level = 0;
                    led_b_level = audio_peak_level;
                end
                2'd2: begin
                    led_r_level = 0;
                    led_g_level = audio_peak_level;
                    led_b_level = 0;
                end
                default: begin
                    led_r_level = audio_peak_level;
                    led_g_level = audio_peak_level >> 1;
                    led_b_level = 0;
                end
            endcase

            rgb0[0] = (led_pwm_phase < led_r_level);
            rgb0[1] = (led_pwm_phase < led_g_level);
            rgb0[2] = (led_pwm_phase < led_b_level);
            rgb1[0] = (led_pwm_phase < (led_r_level >> 1));
            rgb1[1] = (led_pwm_phase < (led_g_level >> 1));
            rgb1[2] = (led_pwm_phase < (led_b_level >> 1));
    end

    // Snapshot one keyboard row per vertical blank. This keeps waterfall
    // writes out of active scanout and retains a frame-by-frame history.
    always_ff @(posedge clk_25MHz) begin
        if (reset_ah) begin
            waterfall_wr_row <= 0;
            waterfall_sweep_index <= 0;
            waterfall_sweep_active <= 0;
            waterfall_key_snapshot <= 0;
            waterfall_wave_snapshot <= 0;
            waterfall_white_read_data <= 0;
            waterfall_row_valid <= 0;
            for (int row = 0; row < 128; row++)
                waterfall_row_wave[row] <= 0;
        end else begin
            if (frame_tick) begin
                waterfall_wr_row <= waterfall_wr_row + 1'b1;
                waterfall_key_snapshot <= hw_active_keys_sync2;
                waterfall_wave_snapshot <= wave_sel_sync2;
                waterfall_sweep_index <= 0;
                waterfall_sweep_active <= 1;
            end else if (vertical_blank && waterfall_sweep_active) begin
                waterfall_ram[{waterfall_wr_row, waterfall_sweep_index}] <=
                    waterfall_key_snapshot[waterfall_sweep_index] ?
                    ((waterfall_wave_snapshot == 2'd3) ? 2'b01 :
                     (waterfall_wave_snapshot == 2'd0) ? 2'b10 : 2'b11) :
                    2'b00;
                if (waterfall_sweep_index == 7'd87) begin
                    waterfall_sweep_active <= 0;
                    waterfall_row_valid[waterfall_wr_row] <= 1;
                    waterfall_row_wave[waterfall_wr_row] <=
                        waterfall_wave_snapshot;
                end else begin
                    waterfall_sweep_index <= waterfall_sweep_index + 1'b1;
                end
            end

            if (!(vertical_blank && waterfall_sweep_active))
                waterfall_white_read_data <=
                    waterfall_ram[waterfall_white_fetch_addr];
        end
    end

    always_ff @(posedge clk_25MHz) begin
        if (reset_ah) begin
            waterfall_read_data <= 0;
            waterfall_read_valid <= 0;
            waterfall_read_wave <= 0;
        end else begin
            waterfall_read_data <= waterfall_ram[waterfall_fetch_addr];
            waterfall_read_valid <=
                waterfall_row_valid[waterfall_fetch_addr[13:7]];
            waterfall_read_wave <=
                waterfall_row_wave[waterfall_fetch_addr[13:7]];
        end
    end

    // Trigger scope capture on an upward zero crossing, with a 512-sample
    // fallback so silence still produces a fresh trace.
    always_ff @(posedge axi_aclk) begin
        if (reset_ah) begin
            scope_write_index <= 0;
            scope_auto_trigger_count <= 0;
            scope_previous_sample_100 <= 8'd128;
            scope_capture_active <= 0;
            scope_valid_frame <= 0;
        end else if (scope_sample_tick) begin
            scope_previous_sample_100 <= scope_sample;
            if (!scope_capture_active) begin
                if ((scope_previous_sample_100 < 8'd128 &&
                     scope_sample >= 8'd128) ||
                    (scope_auto_trigger_count == 9'd511)) begin
                    scope_ram[0] <= scope_sample;
                    scope_write_index <= 9'd1;
                    scope_capture_active <= 1;
                    scope_auto_trigger_count <= 0;
                end else begin
                    scope_auto_trigger_count <= scope_auto_trigger_count + 1'b1;
                end
            end else begin
                scope_ram[scope_write_index] <= scope_sample;
                if (scope_write_index == 9'd511) begin
                    scope_write_index <= 0;
                    scope_capture_active <= 0;
                    scope_valid_frame <= 1;
                end else begin
                    scope_write_index <= scope_write_index + 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk_25MHz) begin
        if (reset_ah) begin
            scope_read_sample <= 8'd128;
            scope_previous_read_sample <= 8'd128;
        end else begin
            scope_read_sample <= scope_ram[scope_read_addr];
            scope_previous_read_sample <= scope_read_sample;
        end
    end

// AXI control plane and block RAM read port share the system clock.
// Instantiation of Axi Bus Interface AXI
hdmi_text_controller_v2_0_AXI # ( 
    .C_S_AXI_DATA_WIDTH(C_AXI_DATA_WIDTH),
    .C_S_AXI_ADDR_WIDTH(C_AXI_ADDR_WIDTH)
) hdmi_text_controller_v2_0_AXI_inst (
    .S_AXI_ACLK(axi_aclk),
    .S_AXI_ARESETN(axi_aresetn),
    .S_AXI_AWADDR(axi_awaddr),
    .S_AXI_AWPROT(axi_awprot),
    .S_AXI_AWVALID(axi_awvalid),
    .S_AXI_AWREADY(axi_awready),
    .S_AXI_WDATA(axi_wdata),
    .S_AXI_WSTRB(axi_wstrb),
    .S_AXI_WVALID(axi_wvalid),
    .S_AXI_WREADY(axi_wready),
    .S_AXI_BRESP(axi_bresp),
    .S_AXI_BVALID(axi_bvalid),
    .S_AXI_BREADY(axi_bready),
    .S_AXI_ARADDR(axi_araddr),
    .S_AXI_ARPROT(axi_arprot),
    .S_AXI_ARVALID(axi_arvalid),
    .S_AXI_ARREADY(axi_arready),
    .S_AXI_RDATA(axi_rdata),
    .S_AXI_RRESP(axi_rresp),
    .S_AXI_RVALID(axi_rvalid),
    .S_AXI_RREADY(axi_rready),
    
    .vsync(vsync),
    .DrawX(drawX),
    .DrawY(drawY),
    .bram_addr(bram_addr),
    .palette_regs(palette_regs),
    .doutb(doutb),
    .active_keys(active_keys),
    .tuning_words(tuning_words),
    .voice_gate(voice_gate),
    .wave_sel(wave_sel),
    .wave_override_enable(wave_override_enable),
    .echo_en(echo_en),
    .midi_event_valid(midi_event_valid),
    .midi_event_packet(midi_event_packet),
    .adsr_config(adsr_config),
    .firmware_status(firmware_status),
    .master_vol(master_vol),
    .arp_mode(arp_mode),
    .arp_rate_div(arp_rate_div)
);


//Instiante clocking wizard, VGA sync generator modules, and VGA-HDMI IP here. For a hint, refer to the provided
//top-level from the previous lab. You should get the IP to generate a valid HDMI signal (e.g. blue screen or gradient)
//prior to working on the text drawing.

    // Generate the 25 MHz pixel clock and its 5x TMDS serializer clock.
    clk_wiz_0 clk_wiz (
        .clk_out1(clk_25MHz),
        .clk_out2(clk_125MHz),
        .reset(reset_ah),
        .locked(locked),
        .clk_in1(Clk)
    );
    
    //VGA Sync signal generator
    vga_controller vga (
        .pixel_clk(clk_25MHz),
        .reset(reset_ah),
        .hs(hsync),
        .vs(vsync),
        .active_nblank(vde),
        .drawX(drawX),
        .drawY(drawY)
    );    

    // Convert 640x480 RGB/sync timing into the board's differential TMDS lanes.
    hdmi_tx_0 vga_to_hdmi (
        //Clocking and Reset
        .pix_clk(clk_25MHz),
        .pix_clkx5(clk_125MHz),
        .pix_clk_locked(locked),
        .rst(reset_ah),
        //Color and Sync Signals
        .red(red),
        .green(green),
        .blue(blue),
        .hsync(hsync),
        .vsync(vsync),
        .vde(vde),
        
        //aux Data (unused)
        .aux0_din(4'b0),
        .aux1_din(4'b0),
        .aux2_din(4'b0),
        .ade(1'b0),
        
        //Differential outputs
        .TMDS_CLK_P(hdmi_clk_p),          
        .TMDS_CLK_N(hdmi_clk_n),          
        .TMDS_DATA_P(hdmi_tx_p),         
        .TMDS_DATA_N(hdmi_tx_n)          
    );

    
    piano_mapper piano_instance(
        .Clk(clk_25MHz),
        .Reset(reset_ah),
        .DrawX(drawX),
        .DrawY(drawY),
        .blank(~vde),
        .active_keys(display_active_keys),
        .scope_sample(scope_read_sample),
        .scope_previous_sample(scope_previous_read_sample),
        .scope_valid(scope_valid_sync2),
        .wave_sel(wave_sel_sync2),
        .spec_band(spec_band_snapshot),
        .waterfall_data(waterfall_read_data),
        .waterfall_white_data(waterfall_white_read_data),
        .waterfall_valid(waterfall_read_valid),
        .waterfall_wave(waterfall_read_wave),
        .waterfall_wr_row(waterfall_wr_row),
        .waterfall_fetch_addr(waterfall_fetch_addr),
        .waterfall_white_fetch_addr(waterfall_white_fetch_addr),
        .voice_gate(voice_gate_sync2),
        .adsr_config(adsr_config_sync2),
        .firmware_status(firmware_status_sync2),
        .master_vol(master_vol_sync2),
        .arp_mode(arp_mode_sync2),
        .sustain_pedal(effect_status_sync2[0]),
        .echo_en(effect_status_sync2[1]),
        .Red(red),
        .Green(green),
        .Blue(blue)
    );

    midi_synth_engine midi_engine_instance(
        .Clk(axi_aclk),
        .Reset(reset_ah),
        .event_valid(midi_event_valid),
        .event_packet(midi_event_packet),
        .arp_mode(arp_mode),
        .arp_rate_div(arp_rate_div),
        .voice_idle(voice_idle),
        .tuning_words(engine_tuning_words),
        .velocity_words(velocity_words),
        .voice_notes(engine_voice_notes),
        .voice_gate(engine_voice_gate),
        .voice_sustained(voice_sustained),
        .voice_clear(voice_clear),
        .hw_active_keys(hw_active_keys),
        .wave_sel(engine_wave_sel),
        .sustain_pedal(sustain_pedal)
    );

    poly_synth_core synth_instance(
        .Clk(axi_aclk),
        .Reset(reset_ah),
        .tuning_words(engine_tuning_words),
        .voice_notes(engine_voice_notes),
        .voice_gate(engine_voice_gate),
        .voice_sustained(voice_sustained),
        .velocity_words(velocity_words),
        .voice_clear(voice_clear),
        .adsr_config(adsr_config),
        .wave_sel(selected_wave),
        .echo_en(echo_en),
        .master_vol(master_vol),
        .voice_idle(voice_idle),
        .scope_sample(scope_sample),
        .scope_sample_tick(scope_sample_tick),
        .spec_band(analyzer_spec_band),
        .audio_peak_level(audio_peak_level),
        .audio_out(audio_out)
    );
    
// User logic ends

endmodule
