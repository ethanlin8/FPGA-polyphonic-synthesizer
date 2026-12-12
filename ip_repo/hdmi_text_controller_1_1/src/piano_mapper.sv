// 640x480 HUD, scope, spectrum, waterfall, and 88-key piano pixel renderer.
// Clock domain: Clk at 100 MHz. Ports: VGA coordinates, synth state, RGB and waterfall reads.
module piano_mapper (
    input  logic        Clk,
    input  logic        Reset,
    input  logic [9:0]  DrawX,
    input  logic [9:0]  DrawY,
    input  logic        blank,
    input  logic [87:0] active_keys,
    input  logic [7:0]  scope_sample,
    input  logic [7:0]  scope_previous_sample,
    input  logic        scope_valid,
    input  logic [1:0]  wave_sel,
    input  logic [47:0] spec_band,
    input  logic [1:0]  waterfall_data,
    input  logic [1:0]  waterfall_white_data,
    input  logic        waterfall_valid,
    input  logic [1:0]  waterfall_wave,
    input  logic [6:0]  waterfall_wr_row,
    input logic        sustain_pedal,
    input logic        echo_en,
    input  logic [7:0]  voice_gate,
    input  logic [31:0] adsr_config,
    input  logic [4:0]  firmware_status,
    input logic [7:0]  master_vol,
    input logic [1:0]  arp_mode,
    output logic [13:0] waterfall_fetch_addr,
    output logic [13:0] waterfall_white_fetch_addr,
    output logic [3:0] Red,
    output logic [3:0] Green,
    output logic [3:0] Blue
);

    // 1. Pixel layout and palette. Bounds preserve the existing inclusive/exclusive edges.
    localparam logic [9:0] HUD_Y_END = 10'd64;
    localparam logic [9:0] SCOPE_X_MIN = 10'd24;
    localparam logic [9:0] SCOPE_X_MAX = 10'd407;
    localparam logic [9:0] SCOPE_Y_MIN = 10'd72;
    localparam logic [9:0] SCOPE_Y_MAX = 10'd223;
    localparam logic [9:0] SCOPE_CENTER_Y = 10'd148;
    localparam logic [9:0] SPECTRUM_X_MIN = 10'd424;
    localparam logic [9:0] SPECTRUM_X_MAX = 10'd615;
    localparam logic [9:0] SPECTRUM_BAR_X_MIN = 10'd428;
    localparam logic [9:0] SPECTRUM_Y_MIN = 10'd72;
    localparam logic [9:0] SPECTRUM_Y_MAX = 10'd223;
    localparam logic [9:0] SPECTRUM_BASELINE_Y = 10'd215;
    localparam logic [6:0] SPECTRUM_YELLOW_HEIGHT = 7'd54;
    localparam logic [6:0] SPECTRUM_GREEN_HEIGHT = 7'd27;
    localparam logic [9:0] WATERFALL_X_MIN = 10'd8;
    localparam logic [9:0] WATERFALL_X_END = 10'd632;
    localparam logic [9:0] WATERFALL_Y_MIN = 10'd232;
    localparam logic [9:0] WATERFALL_Y_MAX = 10'd359;
    localparam logic [8:0] WATERFALL_LAST_ROW_OFFSET = 9'd359;
    localparam logic [9:0] PIANO_X_MIN = 10'd8;
    localparam logic [9:0] PIANO_X_END = 10'd632;
    localparam logic [9:0] PIANO_Y_MIN = 10'd364;
    localparam logic [9:0] PIANO_Y_END = 10'd460;
    localparam logic [9:0] PIANO_BLACK_KEY_END_Y = 10'd422;
    localparam logic [9:0] PIANO_SCAN_RESET_X = 10'd7;
    localparam logic [9:0] PIANO_WHITE_KEY_WIDTH = 10'd12;
    localparam logic [3:0] PIANO_BLACK_KEY_LEFT_EDGE = 4'd2;
    localparam logic [3:0] PIANO_BLACK_KEY_RIGHT_EDGE = 4'd8;
    localparam logic [9:0] RASTER_LAST_X = 10'd799;
    localparam logic [9:0] RASTER_LAST_Y = 10'd524;
    localparam logic [9:0] FRAME_START_Y = 10'd480;
    localparam logic [9:0] HUD_TEXT_Y = 10'd12;
    localparam logic [9:0] HUD_TEXT_Y_END = 10'd18;
    localparam logic [9:0] HUD_WAVE_LABEL_X = 10'd8;
    localparam logic [9:0] HUD_WAVE_LABEL_END_X = 10'd24;
    localparam logic [9:0] HUD_WAVE_VALUE_X = 10'd32;
    localparam logic [9:0] HUD_WAVE_VALUE_END_X = 10'd52;
    localparam logic [9:0] HUD_VOICE_LABEL_X = 10'd78;
    localparam logic [9:0] HUD_VOICE_LABEL_END_X = 10'd98;
    localparam logic [9:0] HUD_OCTAVE_LABEL_X = 10'd326;
    localparam logic [9:0] HUD_OCTAVE_LABEL_END_X = 10'd350;
    localparam logic [9:0] HUD_STATUS_LABEL_X = 10'd410;
    localparam logic [9:0] HUD_STATUS_LABEL_END_X = 10'd434;
    localparam logic [9:0] HUD_SUSTAIN_LABEL_X = 10'd456;
    localparam logic [9:0] HUD_SUSTAIN_LABEL_END_X = 10'd468;
    localparam logic [9:0] HUD_ECHO_LABEL_X = 10'd488;
    localparam logic [9:0] HUD_ECHO_LABEL_END_X = 10'd504;
    localparam logic [9:0] HUD_VOLUME_LABEL_X = 10'd520;
    localparam logic [9:0] HUD_VOLUME_LABEL_END_X = 10'd532;
    localparam logic [9:0] HUD_VOICE_Y = 10'd13;
    localparam logic [9:0] HUD_VOICE_Y_END = 10'd20;
    localparam logic [9:0] HUD_VOICE_LED_X = 10'd108;
    localparam logic [9:0] HUD_VOICE_LED_WIDTH = 10'd8;
    localparam logic [9:0] HUD_VOICE_LED_PITCH = 10'd12;
    localparam logic [9:0] HUD_ADSR_Y = 10'd22;
    localparam logic [9:0] HUD_ADSR_Y_END = 10'd50;
    localparam logic [9:0] HUD_ADSR_ATTACK_Y = 10'd22;
    localparam logic [9:0] HUD_ADSR_DECAY_Y = 10'd29;
    localparam logic [9:0] HUD_ADSR_SUSTAIN_Y = 10'd36;
    localparam logic [9:0] HUD_ADSR_RELEASE_Y = 10'd43;
    localparam logic [9:0] HUD_ADSR_LABEL_X = 10'd250;
    localparam logic [9:0] HUD_ADSR_LABEL_END_X = 10'd254;
    localparam logic [9:0] HUD_ADSR_BAR_X = 10'd264;
    localparam logic [9:0] HUD_ADSR_BAR_END_X = 10'd324;
    localparam logic [9:0] HUD_VOLUME_X = 10'd540;
    localparam logic [9:0] HUD_VOLUME_END_X = 10'd604;
    localparam logic [9:0] HUD_VOLUME_Y = 10'd22;
    localparam logic [9:0] HUD_VOLUME_END_Y = 10'd29;
    localparam logic [9:0] HUD_VOLUME_RIGHT_BORDER_X = 10'd603;
    localparam logic [9:0] HUD_VOLUME_ACTIVE_X = 10'd541;
    localparam logic [9:0] SPECTRUM_BAR_WIDTH = 10'd16;
    localparam integer SPECTRUM_BAND_COUNT = 8;
    localparam integer SPECTRUM_BAND_BITS = 6;
    localparam logic [9:0] SPECTRUM_BAND_PITCH = 10'd24;

    localparam logic [11:0] COLOR_BLACK = 12'h000;
    localparam logic [11:0] COLOR_WATERFALL_GOLD = 12'hFC0;
    localparam logic [11:0] COLOR_WATERFALL_CYAN = 12'h4FF;
    localparam logic [11:0] COLOR_ACTIVE_GREEN = 12'h4F8;
    localparam logic [11:0] COLOR_WATERFALL_PINK = 12'hF4A;
    localparam logic [11:0] COLOR_PRESET_TEXT = 12'h062;
    localparam logic [11:0] COLOR_INDICATOR_OFF = 12'h536;
    localparam logic [11:0] COLOR_TEXT = 12'hCDE;
    localparam logic [11:0] COLOR_VOICE_OFF = 12'h334;
    localparam logic [11:0] COLOR_ADSR_BAR = 12'h4A8;
    localparam logic [11:0] COLOR_VOLUME_BORDER = 12'h345;
    localparam logic [11:0] COLOR_VOLUME_ACTIVE = 12'h4FC;
    localparam logic [11:0] COLOR_VOLUME_INACTIVE = 12'h123;
    localparam logic [11:0] COLOR_SCOPE_BACKGROUND = 12'h041;
    localparam logic [11:0] COLOR_BOX_BORDER = 12'h174;
    localparam logic [11:0] COLOR_SCOPE_TRACE = 12'h5FC;
    localparam logic [11:0] COLOR_SPECTRUM_BACKGROUND = 12'h031;
    localparam logic [11:0] COLOR_SPECTRUM_PEAK = 12'hFF8;
    localparam logic [11:0] COLOR_SPECTRUM_CYAN = 12'h2CF;
    localparam logic [11:0] COLOR_WATERFALL_BACKGROUND = 12'h010;
    localparam logic [11:0] COLOR_ACTIVE_KEY = 12'hF80;
    localparam logic [11:0] COLOR_BLACK_KEY = 12'h111;
    localparam logic [11:0] COLOR_KEY_SEPARATOR = 12'h444;
    localparam logic [11:0] COLOR_WHITE_KEY = 12'hFFF;
    localparam integer ADSR_ATTACK_MSB = 7;
    localparam integer ADSR_ATTACK_LSB = 0;
    localparam integer ADSR_DECAY_MSB = 15;
    localparam integer ADSR_DECAY_LSB = 8;
    localparam integer ADSR_SUSTAIN_MSB = 23;
    localparam integer ADSR_SUSTAIN_LSB = 16;
    localparam integer ADSR_RELEASE_MSB = 31;
    localparam integer ADSR_RELEASE_LSB = 24;
    localparam integer FIRMWARE_OCTAVE_MSB = 2;
    localparam integer FIRMWARE_OCTAVE_LSB = 0;
    localparam integer FIRMWARE_MODE_MSB = 4;
    localparam integer FIRMWARE_MODE_LSB = 3;

    // 2. Keyboard mapping and display helpers.
    logic [5:0] white_idx;
    logic [3:0] local_x;
    logic [3:0] octave_note_index;
    logic [6:0] white_midi_counter;
    logic [6:0] white_note;
    logic [6:0] current_black_note;
    logic [6:0] previous_black_note;
    logic [6:0] black_note;
    logic black_hit;
    logic [3:0] text_index;
    logic [1:0] text_column;
    logic [2:0] text_row;
    logic [7:0] text_character;
    logic text_active;
    logic [9:0] sample_y;
    logic [9:0] previous_sample_y;
    logic [9:0] trace_top;
    logic [9:0] trace_bottom;
    logic trace_pixel;
    logic [7:0] sample_value;
    logic [7:0] previous_sample_value;
    logic [9:0] waterfall_next_x;
    logic [9:0] waterfall_next_y;
    logic [8:0] waterfall_fetch_offset;
    logic [6:0] waterfall_fetch_row;
    logic waterfall_next_in;
    logic [6:0] waterfall_next_key;
    logic [6:0] waterfall_next_white_key;
    logic [9:0] waterfall_x_q;
    logic [9:0] waterfall_y_q;
    logic waterfall_in_q;
    logic [6:0] waterfall_key_q;
    logic [6:0] waterfall_white_key_q;
    logic [2:0] spectrum_index;
    logic [2:0] spectrum_column;
    logic [5:0] spectrum_level;
    logic [5:0] spectrum_peak;
    logic [6:0] spectrum_segment;
    logic [9:0] spectrum_bar_top;
    logic [9:0] spectrum_peak_top;
    logic [5:0] peak_hold [0:7];
    logic [3:0] peak_decay_count [0:7];

    function automatic logic [2:0] white_interval(input logic [3:0] note_index);
        case (note_index)
            4'd11, 4'd4: white_interval = 3'd1;
            default: white_interval = 3'd2;
        endcase
    endfunction

    function automatic logic [6:0] black_after_white(input logic [5:0] index);
        case (index)
            6'd0:  black_after_white = 7'd22;
            6'd2:  black_after_white = 7'd25;
            6'd3:  black_after_white = 7'd27;
            6'd5:  black_after_white = 7'd30;
            6'd6:  black_after_white = 7'd32;
            6'd7:  black_after_white = 7'd34;
            6'd9:  black_after_white = 7'd37;
            6'd10: black_after_white = 7'd39;
            6'd12: black_after_white = 7'd42;
            6'd13: black_after_white = 7'd44;
            6'd14: black_after_white = 7'd46;
            6'd16: black_after_white = 7'd49;
            6'd17: black_after_white = 7'd51;
            6'd19: black_after_white = 7'd54;
            6'd20: black_after_white = 7'd56;
            6'd21: black_after_white = 7'd58;
            6'd23: black_after_white = 7'd61;
            6'd24: black_after_white = 7'd63;
            6'd26: black_after_white = 7'd66;
            6'd27: black_after_white = 7'd68;
            6'd28: black_after_white = 7'd70;
            6'd30: black_after_white = 7'd73;
            6'd31: black_after_white = 7'd75;
            6'd33: black_after_white = 7'd78;
            6'd34: black_after_white = 7'd80;
            6'd35: black_after_white = 7'd82;
            6'd37: black_after_white = 7'd85;
            6'd38: black_after_white = 7'd87;
            6'd40: black_after_white = 7'd90;
            6'd41: black_after_white = 7'd92;
            6'd42: black_after_white = 7'd94;
            6'd44: black_after_white = 7'd97;
            6'd45: black_after_white = 7'd99;
            6'd47: black_after_white = 7'd102;
            6'd48: black_after_white = 7'd104;
            6'd49: black_after_white = 7'd106;
            default: black_after_white = 7'd0;
        endcase
    endfunction

    // The 88-key bed starts at A0 (MIDI 21); groups of seven white keys advance
    // one octave while preserving the natural semitone gaps for black keys.
    function automatic logic [6:0] white_note_number(input logic [5:0] index);
        logic [6:0] semitone;
        begin
            case (index % 7)
                0: semitone = 0;
                1: semitone = 2;
                2: semitone = 3;
                3: semitone = 5;
                4: semitone = 7;
                5: semitone = 8;
                default: semitone = 10;
            endcase
            white_note_number = 7'd21 + ((index / 7) * 7'd12) + semitone;
        end
    endfunction

    // Convert horizontal pixel position into the black-or-white MIDI key used
    // to index waterfall history; the outer edge pixels belong to black keys.
    function automatic logic [6:0] key_at_x(input logic [9:0] x);
        logic [9:0] offset;
        logic [5:0] white_key;
        logic [3:0] key_x;
        logic [6:0] note;
        begin
            key_at_x = 7'd127;
            if ((x >= PIANO_X_MIN) && (x < PIANO_X_END)) begin
                offset = x - PIANO_X_MIN;
                white_key = offset / PIANO_WHITE_KEY_WIDTH;
                key_x = offset % PIANO_WHITE_KEY_WIDTH;
                note = white_note_number(white_key);
                if ((key_x >= PIANO_BLACK_KEY_RIGHT_EDGE) &&
                    (black_after_white(white_key) != 0))
                    note = black_after_white(white_key);
                else if ((key_x <= PIANO_BLACK_KEY_LEFT_EDGE) &&
                         (white_key != 0) &&
                         (black_after_white(white_key - 1'b1) != 0))
                    note = black_after_white(white_key - 1'b1);
                key_at_x = note - 7'd21;
            end
        end
    endfunction

    function automatic logic [6:0] white_key_at_x(input logic [9:0] x);
        logic [9:0] offset;
        logic [5:0] white_key;
        begin
            white_key_at_x = 7'd127;
            if ((x >= PIANO_X_MIN) && (x < PIANO_X_END)) begin
                offset = x - PIANO_X_MIN;
                white_key = offset / PIANO_WHITE_KEY_WIDTH;
                white_key_at_x = white_note_number(white_key) - 7'd21;
            end
        end
    endfunction

    // Waterfall entries distinguish white-key, black-key, and overlapping
    // notes; waveform color is retained with each historical row.
    function automatic logic [11:0] waterfall_tint(
        input logic [1:0] code,
        input logic [1:0] wave
    );
        begin
            waterfall_tint = COLOR_BLACK;
            case (code)
                2'b01: waterfall_tint = COLOR_WATERFALL_GOLD;
                2'b10: waterfall_tint = COLOR_WATERFALL_CYAN;
                2'b11: begin
                    if (wave == 2'd2) begin
                        waterfall_tint = COLOR_ACTIVE_GREEN;
                    end else begin
                        waterfall_tint = COLOR_WATERFALL_PINK;
                    end
                end
                default: waterfall_tint = COLOR_BLACK;
            endcase
        end
    endfunction

    function automatic logic [2:0] font_row(
        input logic [7:0] character,
        input logic [2:0] row
    );
        begin
            font_row = 3'b000;
            case (character)
                "A": case (row) 0: font_row=3'b111; 1: font_row=3'b101; 2: font_row=3'b111; 3: font_row=3'b101; 4: font_row=3'b101; endcase
                "B": case (row) 0: font_row=3'b110; 1: font_row=3'b101; 2: font_row=3'b110; 3: font_row=3'b101; 4: font_row=3'b110; endcase
                "C": case (row) 0: font_row=3'b111; 1: font_row=3'b100; 2: font_row=3'b100; 3: font_row=3'b100; 4: font_row=3'b111; endcase
                "D": case (row) 0: font_row=3'b110; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b110; endcase
                "E": case (row) 0: font_row=3'b111; 1: font_row=3'b100; 2: font_row=3'b110; 3: font_row=3'b100; 4: font_row=3'b111; endcase
                "G": case (row) 0: font_row=3'b111; 1: font_row=3'b100; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                "H": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b111; 3: font_row=3'b101; 4: font_row=3'b101; endcase
                "I": case (row) 0: font_row=3'b111; 1: font_row=3'b010; 2: font_row=3'b010; 3: font_row=3'b010; 4: font_row=3'b111; endcase
                "L": case (row) 0: font_row=3'b100; 1: font_row=3'b100; 2: font_row=3'b100; 3: font_row=3'b100; 4: font_row=3'b111; endcase
                "N": case (row) 0: font_row=3'b101; 1: font_row=3'b111; 2: font_row=3'b111; 3: font_row=3'b111; 4: font_row=3'b101; endcase
                "O": case (row) 0: font_row=3'b111; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                "P": case (row) 0: font_row=3'b110; 1: font_row=3'b101; 2: font_row=3'b110; 3: font_row=3'b100; 4: font_row=3'b100; endcase
                "Q": case (row) 0: font_row=3'b111; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b111; 4: font_row=3'b001; endcase
                "R": case (row) 0: font_row=3'b110; 1: font_row=3'b101; 2: font_row=3'b110; 3: font_row=3'b101; 4: font_row=3'b101; endcase
                "S": case (row) 0: font_row=3'b111; 1: font_row=3'b100; 2: font_row=3'b111; 3: font_row=3'b001; 4: font_row=3'b111; endcase
                "T": case (row) 0: font_row=3'b111; 1: font_row=3'b010; 2: font_row=3'b010; 3: font_row=3'b010; 4: font_row=3'b010; endcase
                "U": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                "V": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b010; endcase
                "W": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b111; 3: font_row=3'b111; 4: font_row=3'b101; endcase
                "Y": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b010; 3: font_row=3'b010; 4: font_row=3'b010; endcase
                "0": case (row) 0: font_row=3'b111; 1: font_row=3'b101; 2: font_row=3'b101; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                "1": case (row) 0: font_row=3'b010; 1: font_row=3'b110; 2: font_row=3'b010; 3: font_row=3'b010; 4: font_row=3'b111; endcase
                "2": case (row) 0: font_row=3'b110; 1: font_row=3'b001; 2: font_row=3'b010; 3: font_row=3'b100; 4: font_row=3'b111; endcase
                "3": case (row) 0: font_row=3'b110; 1: font_row=3'b001; 2: font_row=3'b010; 3: font_row=3'b001; 4: font_row=3'b110; endcase
                "4": case (row) 0: font_row=3'b101; 1: font_row=3'b101; 2: font_row=3'b111; 3: font_row=3'b001; 4: font_row=3'b001; endcase
                "5": case (row) 0: font_row=3'b111; 1: font_row=3'b100; 2: font_row=3'b110; 3: font_row=3'b001; 4: font_row=3'b110; endcase
                "6": case (row) 0: font_row=3'b011; 1: font_row=3'b100; 2: font_row=3'b110; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                "7": case (row) 0: font_row=3'b111; 1: font_row=3'b001; 2: font_row=3'b010; 3: font_row=3'b010; 4: font_row=3'b010; endcase
                "8": case (row) 0: font_row=3'b111; 1: font_row=3'b101; 2: font_row=3'b111; 3: font_row=3'b101; 4: font_row=3'b111; endcase
                default: font_row = 3'b000;
            endcase
        end
    endfunction

    function automatic logic font_pixel(
        input logic [7:0] character,
        input logic [2:0] row,
        input logic [1:0] column
    );
        logic [2:0] bits;
        begin
            bits = font_row(character, row);
            font_pixel = (column < 3) ? bits[2-column] : 1'b0;
        end
    endfunction

    // Center unsigned audio at 128 and scale it around the scope's midline;
    // the multiply/shift maps the expected range into the visible trace box.
    function automatic logic [9:0] sample_to_y(input logic [7:0] sample);
        logic signed [8:0] delta;
        logic signed [11:0] scaled;
        begin
            delta = $signed({1'b0, sample}) - 9'sd128;
            scaled = (delta * 12'sd9) >>> 4;
            sample_to_y = SCOPE_CENTER_Y - scaled;
        end
    endfunction

    // Compute the next raster pixel's historical row/key address early so the
    // synchronous history RAM output lines up with its registered coordinates.
    // 3. Waterfall address calculation and per-frame spectrum peak hold.
    always_comb begin
        if (DrawX == RASTER_LAST_X) begin
            waterfall_next_x = 0;
            waterfall_next_y = (DrawY == RASTER_LAST_Y) ? 10'd0 :
                               DrawY + 1'b1;
        end else begin
            waterfall_next_x = DrawX + 1'b1;
            waterfall_next_y = DrawY;
        end

        waterfall_fetch_offset = 0;
        waterfall_fetch_row = waterfall_wr_row;
        waterfall_fetch_addr = 0;
        waterfall_white_fetch_addr = 0;
        waterfall_next_in = 1'b0;
        waterfall_next_key = 7'd127;
        waterfall_next_white_key = 7'd127;
        if ((waterfall_next_x >= WATERFALL_X_MIN) &&
            (waterfall_next_x < WATERFALL_X_END) &&
            (waterfall_next_y >= WATERFALL_Y_MIN) &&
            (waterfall_next_y <= WATERFALL_Y_MAX)) begin
            waterfall_next_in = 1'b1;
            waterfall_fetch_offset =
                WATERFALL_LAST_ROW_OFFSET - {1'b0, waterfall_next_y};
            waterfall_fetch_row =
                waterfall_wr_row - waterfall_fetch_offset[6:0];
            waterfall_next_key = key_at_x(waterfall_next_x);
            waterfall_next_white_key = white_key_at_x(waterfall_next_x);
            waterfall_fetch_addr = {
                waterfall_fetch_row,
                waterfall_next_key
            };
            waterfall_white_fetch_addr = {
                waterfall_fetch_row,
                waterfall_next_white_key
            };
        end
    end

    // Register the one-pixel-ahead lookup so synchronous history RAM output
    // stays aligned with the raster position being colored.
    always_ff @(posedge Clk) begin
        if (Reset) begin
            waterfall_x_q <= 0;
            waterfall_y_q <= 0;
            waterfall_in_q <= 1'b0;
            waterfall_key_q <= 7'd127;
            waterfall_white_key_q <= 7'd127;
        end else begin
            waterfall_x_q <= waterfall_next_x;
            waterfall_y_q <= waterfall_next_y;
            waterfall_in_q <= waterfall_next_in;
            waterfall_key_q <= waterfall_next_key;
            waterfall_white_key_q <= waterfall_next_white_key;
        end
    end

    // Peak markers refresh at frame boundaries and fall one level every
    // sixteen frames, avoiding flicker from single-sample spectrum changes.
    always_ff @(posedge Clk) begin
        if (Reset) begin
            for (int band = 0; band < SPECTRUM_BAND_COUNT; band++) begin
                peak_hold[band] <= 0;
                peak_decay_count[band] <= 4'd15;
            end
        end else if ((DrawX == 10'd0) && (DrawY == FRAME_START_Y)) begin
            for (int band = 0; band < 8; band++) begin
                if (spec_band[band*SPECTRUM_BAND_BITS +:
                              SPECTRUM_BAND_BITS] >= peak_hold[band]) begin
                    peak_hold[band] <= spec_band[band*SPECTRUM_BAND_BITS +:
                                                 SPECTRUM_BAND_BITS];
                    peak_decay_count[band] <= 4'd15;
                end else if (peak_decay_count[band] == 0) begin
                    if (peak_hold[band] != 0)
                        peak_hold[band] <= peak_hold[band] - 1'b1;
                    peak_decay_count[band] <= 4'd15;
                end else begin
                    peak_decay_count[band] <= peak_decay_count[band] - 1'b1;
                end
            end
        end
    end

    // Carry white-key number across each 12-pixel pitch; the note interval
    // skips E#/B# so the renderer's black-key map remains chromatic.
    always_ff @(posedge Clk) begin
        if (Reset) begin
            white_idx <= 6'd0;
            local_x <= 4'd0;
            octave_note_index <= 4'd9;
            white_midi_counter <= 7'd21;
        end else if (DrawX == PIANO_SCAN_RESET_X) begin
            white_idx <= 6'd0;
            local_x <= 4'd0;
            octave_note_index <= 4'd9;
            white_midi_counter <= 7'd21;
        end else if ((DrawX >= PIANO_X_MIN) &&
                     (DrawX < PIANO_X_END)) begin
            if (local_x == 4'd11) begin
                local_x <= 4'd0;
                if (white_idx < 6'd51) begin
                    white_idx <= white_idx + 1'b1;
                    white_midi_counter <= white_midi_counter +
                                          white_interval(octave_note_index);
                    if (octave_note_index == 4'd11)
                        octave_note_index <= 4'd0;
                    else
                        octave_note_index <= octave_note_index +
                                             white_interval(octave_note_index);
                end
            end else begin
                local_x <= local_x + 1'b1;
            end
        end
    end

    // Draw the HUD first, then scope/spectrum/history/piano regions in disjoint
    // raster windows; active note colors override the normal key fill.
    // 4. HUD, oscilloscope, spectrum bars, waterfall, and piano pixel output.
    always_comb begin
        Red = 4'h1;
        Green = 4'h1;
        Blue = 4'h3;
        white_note = white_midi_counter;
        current_black_note = black_after_white(white_idx);
        previous_black_note = (white_idx == 0) ? 7'd0 :
                              black_after_white(white_idx - 1'b1);
        black_note = 7'd0;
        black_hit = 1'b0;

        sample_value = scope_valid ? scope_sample : 8'd128;
        previous_sample_value = scope_valid ? scope_previous_sample : 8'd128;
        sample_y = sample_to_y(sample_value);
        previous_sample_y = sample_to_y(previous_sample_value);
        trace_top = (sample_y < previous_sample_y) ? sample_y : previous_sample_y;
        trace_bottom = (sample_y > previous_sample_y) ? sample_y : previous_sample_y;
        trace_pixel = 1'b0;
        text_active = 1'b0;
        text_index = 4'd0;
        text_column = 2'd0;
        text_row = 3'd0;
        text_character = 8'd0;
        spectrum_index = 0;
        spectrum_column = 0;
        for (int band = 0; band < 8; band++) begin
            if ((DrawX >= (SPECTRUM_X_MIN +
                           band*SPECTRUM_BAND_PITCH)) &&
                (DrawX < (SPECTRUM_X_MIN +
                          SPECTRUM_BAND_PITCH +
                          band*SPECTRUM_BAND_PITCH))) begin
                spectrum_column = band[2:0];
                spectrum_index = 7 - band[2:0];
            end
        end
        spectrum_level = spec_band[spectrum_index*SPECTRUM_BAND_BITS +:
                                   SPECTRUM_BAND_BITS];
        spectrum_peak = peak_hold[spectrum_index];
        spectrum_segment = (DrawY < SPECTRUM_BASELINE_Y) ?
                           ((SPECTRUM_BASELINE_Y - DrawY) >> 1) : 7'd0;
        spectrum_bar_top = SPECTRUM_BASELINE_Y -
                           (({4'b0, spectrum_level} << 1) +
                            ({4'b0, spectrum_level} >> 2));
        spectrum_peak_top = SPECTRUM_BASELINE_Y -
                            (({4'b0, spectrum_peak} << 1) +
                             ({4'b0, spectrum_peak} >> 2));

        if (DrawY < HUD_Y_END) begin
            if ((DrawY >= HUD_TEXT_Y) && (DrawY < HUD_TEXT_Y_END) &&
                (DrawX >= HUD_WAVE_LABEL_X) &&
                (DrawX < HUD_WAVE_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_WAVE_LABEL_X) >> 2;
                text_column = (DrawX - HUD_WAVE_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "W";
                    1: text_character = "A";
                    2: text_character = "V";
                    3: text_character = "E";
                    default: text_character = 0;
                endcase
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_WAVE_VALUE_X) &&
                         (DrawX < HUD_WAVE_VALUE_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_WAVE_VALUE_X) >> 2;
                text_column = (DrawX - HUD_WAVE_VALUE_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (wave_sel)
                    0: case (text_index) 0: text_character="S"; 1: text_character="I"; 2: text_character="N"; 3: text_character="E"; default: text_character=0; endcase
                    1: case (text_index) 0: text_character="S"; 1: text_character="A"; 2: text_character="W"; 3: text_character=0; default: text_character=0; endcase
                    2: case (text_index) 0: text_character="S"; 1: text_character="Q"; 2: text_character="R"; 3: text_character=0; default: text_character=0; endcase
                    default: case (text_index) 0: text_character="P"; 1: text_character="I"; 2: text_character="A"; 3: text_character="N"; 4: text_character="O"; default: text_character=0; endcase
                endcase
                {Red, Green, Blue} = COLOR_PRESET_TEXT;
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_VOICE_LABEL_X) &&
                         (DrawX < HUD_VOICE_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_VOICE_LABEL_X) >> 2;
                text_column = (DrawX - HUD_VOICE_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "V";
                    1: text_character = "O";
                    2: text_character = "I";
                    3: text_character = "C";
                    4: text_character = "E";
                    default: text_character = 0;
                endcase
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_OCTAVE_LABEL_X) &&
                         (DrawX < HUD_OCTAVE_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_OCTAVE_LABEL_X) >> 2;
                text_column = (DrawX - HUD_OCTAVE_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "O";
                    1: text_character = "C";
                    2: text_character = "T";
                    3: text_character = 8'h20;
                    4: text_character = "C";
                    5: text_character =
                        8'd48 + firmware_status[FIRMWARE_OCTAVE_MSB:
                                                FIRMWARE_OCTAVE_LSB];
                    default: text_character = 0;
                endcase
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_STATUS_LABEL_X) &&
                         (DrawX < HUD_STATUS_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_STATUS_LABEL_X) >> 2;
                text_column = (DrawX - HUD_STATUS_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                if (arp_mode != 2'b00) begin
                    case (arp_mode)
                        2'b01: case (text_index) 0: text_character="A"; 1: text_character="R"; 2: text_character="P"; 3: text_character=8'h20; 4: text_character="U"; 5: text_character="P"; default: text_character=0; endcase
                        2'b10: case (text_index) 0: text_character="A"; 1: text_character="R"; 2: text_character="P"; 3: text_character=8'h20; 4: text_character="D"; 5: text_character="N"; default: text_character=0; endcase
                        default: case (text_index) 0: text_character="A"; 1: text_character="R"; 2: text_character="P"; 3: text_character=8'h20; 4: text_character="U"; 5: text_character="D"; default: text_character=0; endcase
                    endcase
                end else begin
                    case (firmware_status[FIRMWARE_MODE_MSB:
                                          FIRMWARE_MODE_LSB])
                        0: case (text_index) 0: text_character="I"; 1: text_character="D"; 2: text_character="L"; 3: text_character="E"; default: text_character=0; endcase
                        1: case (text_index) 0: text_character="S"; 1: text_character="O"; 2: text_character="N"; 3: text_character="G"; default: text_character=0; endcase
                        2: case (text_index) 0: text_character="R"; 1: text_character="E"; 2: text_character="C"; 3: text_character=0; endcase
                        default: case (text_index) 0: text_character="L"; 1: text_character="O"; 2: text_character="O"; 3: text_character="P"; default: text_character=0; endcase
                    endcase
                end
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_SUSTAIN_LABEL_X) &&
                         (DrawX < HUD_SUSTAIN_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_SUSTAIN_LABEL_X) >> 2;
                text_column = (DrawX - HUD_SUSTAIN_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "S";
                    1: text_character = "U";
                    2: text_character = "S";
                    default: text_character = 0;
                endcase
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_ECHO_LABEL_X) &&
                         (DrawX < HUD_ECHO_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_ECHO_LABEL_X) >> 2;
                text_column = (DrawX - HUD_ECHO_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "E";
                    1: text_character = "C";
                    2: text_character = "H";
                    3: text_character = "O";
                    default: text_character = 0;
                endcase
            end else if ((DrawY >= HUD_TEXT_Y) &&
                         (DrawY < HUD_TEXT_Y_END) &&
                         (DrawX >= HUD_VOLUME_LABEL_X) &&
                         (DrawX < HUD_VOLUME_LABEL_END_X)) begin
                text_active = 1'b1;
                text_index = (DrawX - HUD_VOLUME_LABEL_X) >> 2;
                text_column = (DrawX - HUD_VOLUME_LABEL_X) & 2'b11;
                text_row = DrawY - HUD_TEXT_Y;
                case (text_index)
                    0: text_character = "V";
                    1: text_character = "O";
                    2: text_character = "L";
                    default: text_character = 0;
                endcase
            end

            if (text_active && font_pixel(text_character, text_row, text_column)) begin
                if ((DrawX >= HUD_SUSTAIN_LABEL_X) &&
                    (DrawX < HUD_SUSTAIN_LABEL_END_X))
                    {Red, Green, Blue} = sustain_pedal ?
                                         COLOR_ACTIVE_GREEN : COLOR_INDICATOR_OFF;
                else if ((DrawX >= HUD_ECHO_LABEL_X) &&
                         (DrawX < HUD_ECHO_LABEL_END_X))
                    {Red, Green, Blue} = echo_en ?
                                         COLOR_ACTIVE_GREEN : COLOR_INDICATOR_OFF;
                else
                    {Red, Green, Blue} = COLOR_TEXT;
            end

            if ((DrawY >= HUD_VOICE_Y) && (DrawY < HUD_VOICE_Y_END)) begin
                for (int led = 0; led < 8; led++) begin
                    if ((DrawX >= (HUD_VOICE_LED_X +
                                   led*HUD_VOICE_LED_PITCH)) &&
                        (DrawX < (HUD_VOICE_LED_X + HUD_VOICE_LED_WIDTH +
                                  led*HUD_VOICE_LED_PITCH))) begin
                        if (voice_gate[led])
                            {Red, Green, Blue} = COLOR_ACTIVE_GREEN;
                        else
                            {Red, Green, Blue} = COLOR_VOICE_OFF;
                    end
                end
            end

            if ((DrawY >= HUD_ADSR_Y) && (DrawY < HUD_ADSR_Y_END)) begin
                case (DrawY)
                    HUD_ADSR_ATTACK_Y, HUD_ADSR_ATTACK_Y + 1,
                    HUD_ADSR_ATTACK_Y + 2, HUD_ADSR_ATTACK_Y + 3,
                    HUD_ADSR_ATTACK_Y + 4: begin
                        if (DrawX >= HUD_ADSR_LABEL_X &&
                            DrawX < HUD_ADSR_LABEL_END_X &&
                            font_pixel("A", DrawY - HUD_ADSR_ATTACK_Y,
                                       DrawX - HUD_ADSR_LABEL_X))
                            {Red, Green, Blue} = COLOR_TEXT;
                        if (DrawX >= HUD_ADSR_BAR_X &&
                            DrawX < HUD_ADSR_BAR_END_X &&
                            (DrawX-10'd264) <
                            (({8'd0, adsr_config[ADSR_ATTACK_MSB:
                                                ADSR_ATTACK_LSB]} *
                              16'd60) >> 8))
                            {Red, Green, Blue} = COLOR_ADSR_BAR;
                    end
                    HUD_ADSR_DECAY_Y, HUD_ADSR_DECAY_Y + 1,
                    HUD_ADSR_DECAY_Y + 2, HUD_ADSR_DECAY_Y + 3,
                    HUD_ADSR_DECAY_Y + 4: begin
                        if (DrawX >= HUD_ADSR_LABEL_X &&
                            DrawX < HUD_ADSR_LABEL_END_X &&
                            font_pixel("D", DrawY - HUD_ADSR_DECAY_Y,
                                       DrawX - HUD_ADSR_LABEL_X))
                            {Red, Green, Blue} = COLOR_TEXT;
                        if (DrawX >= HUD_ADSR_BAR_X &&
                            DrawX < HUD_ADSR_BAR_END_X &&
                            (DrawX-10'd264) <
                            (({8'd0, adsr_config[ADSR_DECAY_MSB:
                                                ADSR_DECAY_LSB]} *
                              16'd60) >> 8))
                            {Red, Green, Blue} = COLOR_ADSR_BAR;
                    end
                    HUD_ADSR_SUSTAIN_Y, HUD_ADSR_SUSTAIN_Y + 1,
                    HUD_ADSR_SUSTAIN_Y + 2, HUD_ADSR_SUSTAIN_Y + 3,
                    HUD_ADSR_SUSTAIN_Y + 4: begin
                        if (DrawX >= HUD_ADSR_LABEL_X &&
                            DrawX < HUD_ADSR_LABEL_END_X &&
                            font_pixel("S", DrawY - HUD_ADSR_SUSTAIN_Y,
                                       DrawX - HUD_ADSR_LABEL_X))
                            {Red, Green, Blue} = COLOR_TEXT;
                        if (DrawX >= HUD_ADSR_BAR_X &&
                            DrawX < HUD_ADSR_BAR_END_X &&
                            (DrawX-10'd264) <
                            (({8'd0, adsr_config[ADSR_SUSTAIN_MSB:
                                                ADSR_SUSTAIN_LSB]} *
                              16'd60) >> 8))
                            {Red, Green, Blue} = COLOR_ADSR_BAR;
                    end
                    HUD_ADSR_RELEASE_Y, HUD_ADSR_RELEASE_Y + 1,
                    HUD_ADSR_RELEASE_Y + 2, HUD_ADSR_RELEASE_Y + 3,
                    HUD_ADSR_RELEASE_Y + 4: begin
                        if (DrawX >= HUD_ADSR_LABEL_X &&
                            DrawX < HUD_ADSR_LABEL_END_X &&
                            font_pixel("R", DrawY - HUD_ADSR_RELEASE_Y,
                                       DrawX - HUD_ADSR_LABEL_X))
                            {Red, Green, Blue} = COLOR_TEXT;
                        if (DrawX >= HUD_ADSR_BAR_X &&
                            DrawX < HUD_ADSR_BAR_END_X &&
                            (DrawX-10'd264) <
                            (({8'd0, adsr_config[ADSR_RELEASE_MSB:
                                                ADSR_RELEASE_LSB]} *
                              16'd60) >> 8))
                            {Red, Green, Blue} = COLOR_ADSR_BAR;
                    end
                    default: begin
                    end
                endcase
            end

            if ((DrawY >= HUD_VOLUME_Y) && (DrawY < HUD_VOLUME_END_Y) &&
                (DrawX >= HUD_VOLUME_X) && (DrawX < HUD_VOLUME_END_X)) begin
                if ((DrawY == HUD_VOLUME_Y) ||
                    (DrawY == HUD_VOLUME_END_Y - 10'd1) ||
                    (DrawX == HUD_VOLUME_X) ||
                    (DrawX == HUD_VOLUME_RIGHT_BORDER_X))
                    {Red, Green, Blue} = COLOR_VOLUME_BORDER;
                else if ((DrawX - HUD_VOLUME_ACTIVE_X) <
                         {2'b0, master_vol[7:2]})
                    {Red, Green, Blue} = COLOR_VOLUME_ACTIVE;
                else
                    {Red, Green, Blue} = COLOR_VOLUME_INACTIVE;
            end
        end else if ((DrawX >= SCOPE_X_MIN) && (DrawX <= SCOPE_X_MAX) &&
                     (DrawY >= SCOPE_Y_MIN) && (DrawY <= SCOPE_Y_MAX)) begin
            {Red, Green, Blue} = COLOR_SCOPE_BACKGROUND;
            if ((DrawY == SCOPE_CENTER_Y) ||
                (DrawX == SCOPE_X_MIN) || (DrawX == SCOPE_X_MAX) ||
                (DrawY == SCOPE_Y_MIN) || (DrawY == SCOPE_Y_MAX))
                {Red, Green, Blue} = COLOR_BOX_BORDER;
            if ((DrawY >= trace_top) && (DrawY <= trace_bottom))
                trace_pixel = 1'b1;
            if (trace_pixel)
                {Red, Green, Blue} = COLOR_SCOPE_TRACE;
        end else if ((DrawX >= SPECTRUM_X_MIN) &&
                     (DrawX <= SPECTRUM_X_MAX) &&
                     (DrawY >= SPECTRUM_Y_MIN) &&
                     (DrawY <= SPECTRUM_Y_MAX)) begin
            {Red, Green, Blue} = COLOR_SPECTRUM_BACKGROUND;
            if ((DrawX == SPECTRUM_X_MIN) || (DrawX == SPECTRUM_X_MAX) ||
                (DrawY == SPECTRUM_Y_MIN) || (DrawY == SPECTRUM_Y_MAX) ||
                (DrawY == SPECTRUM_BASELINE_Y))
                {Red, Green, Blue} = COLOR_BOX_BORDER;
            else             if ((DrawX >= (SPECTRUM_BAR_X_MIN +
                                spectrum_column*SPECTRUM_BAND_PITCH)) &&
                     (DrawX < (SPECTRUM_BAR_X_MIN + SPECTRUM_BAR_WIDTH +
                               spectrum_column*SPECTRUM_BAND_PITCH)) &&
                     (spectrum_level != 0) &&
                     (spectrum_peak != 0) &&
                     (DrawY >= spectrum_peak_top) &&
                     (DrawY < (spectrum_peak_top + 10'd2)))
                {Red, Green, Blue} = COLOR_SPECTRUM_PEAK;
            else if ((DrawX >= (SPECTRUM_BAR_X_MIN +
                                spectrum_column*SPECTRUM_BAND_PITCH)) &&
                     (DrawX < (SPECTRUM_BAR_X_MIN + SPECTRUM_BAR_WIDTH +
                               spectrum_column*SPECTRUM_BAND_PITCH)) &&
                     (spectrum_level != 0) &&
                     (DrawY >= spectrum_bar_top) &&
                     (DrawY < SPECTRUM_BASELINE_Y)) begin
                if (DrawY[2:0] == 3'd7)
                    {Red, Green, Blue} = COLOR_SPECTRUM_BACKGROUND;
                else if (spectrum_segment >= SPECTRUM_YELLOW_HEIGHT)
                    {Red, Green, Blue} = COLOR_WATERFALL_GOLD;
                else if (spectrum_segment >= SPECTRUM_GREEN_HEIGHT)
                    {Red, Green, Blue} = COLOR_ACTIVE_GREEN;
                else
                    {Red, Green, Blue} = COLOR_SPECTRUM_CYAN;
            end
        end else if (waterfall_in_q &&
                     (waterfall_x_q >= WATERFALL_X_MIN) &&
                     (waterfall_x_q < WATERFALL_X_END) &&
                     (waterfall_y_q >= WATERFALL_Y_MIN) &&
                     (waterfall_y_q <= WATERFALL_Y_MAX)) begin
            {Red, Green, Blue} = COLOR_WATERFALL_BACKGROUND;
            if (waterfall_valid &&
                (waterfall_key_q != waterfall_white_key_q) &&
                (waterfall_data != 2'b00))
                {Red, Green, Blue} =
                    waterfall_tint(waterfall_data, waterfall_wave);
            else if (waterfall_valid &&
                     (waterfall_white_data != 2'b00))
                {Red, Green, Blue} =
                    waterfall_tint(waterfall_white_data, waterfall_wave);
        end else if ((DrawY >= PIANO_Y_MIN) && (DrawY < PIANO_Y_END) &&
                     (DrawX >= PIANO_X_MIN) && (DrawX < PIANO_X_END)) begin
            if ((DrawX >= PIANO_X_MIN) && (DrawX < PIANO_X_END)) begin
                if ((local_x >= 4'd8) && (current_black_note != 0)) begin
                    black_hit = 1'b1;
                    black_note = current_black_note;
                end else if ((local_x <= 4'd2) && (white_idx != 0) &&
                             (previous_black_note != 0)) begin
                    black_hit = 1'b1;
                    black_note = previous_black_note;
                end

                if ((DrawY < PIANO_BLACK_KEY_END_Y) && black_hit) begin
                    if (active_keys[black_note - 7'd21])
                        {Red, Green, Blue} = COLOR_ACTIVE_KEY;
                    else
                        {Red, Green, Blue} = COLOR_BLACK_KEY;
                end else if (local_x == 0) begin
                    {Red, Green, Blue} = COLOR_KEY_SEPARATOR;
                end else if (active_keys[white_note - 7'd21]) begin
                    {Red, Green, Blue} = COLOR_ACTIVE_KEY;
                end else begin
                    {Red, Green, Blue} = COLOR_WHITE_KEY;
                end
            end
        end

        if (blank)
            {Red, Green, Blue} = COLOR_BLACK;
    end

endmodule
