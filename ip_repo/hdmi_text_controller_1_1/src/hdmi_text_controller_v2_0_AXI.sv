// AXI4-Lite synth control, palette RAM, and VGA readback interface.
// Clock domain: S_AXI_ACLK at 100 MHz. Ports: AXI slave, pixel state, synth controls.
`timescale 1ns / 1ps
`timescale 1 ns / 1 ps

module hdmi_text_controller_v2_0_AXI #
(


    parameter integer C_S_AXI_DATA_WIDTH	= 32,
    parameter integer C_S_AXI_ADDR_WIDTH	= 16
)
(
    input logic vsync,
    input logic [9:0] DrawX, DrawY,
    input logic [10:0] bram_addr,
    output logic [C_S_AXI_DATA_WIDTH-1:0] palette_regs [8],
    output logic [C_S_AXI_DATA_WIDTH-1:0] doutb,
    output logic [63:0] active_keys,
    output logic [255:0] tuning_words,
    output logic [7:0] voice_gate,
    output logic [1:0] wave_sel,
    output logic wave_override_enable,
    output logic echo_en,
    output logic midi_event_valid,
    output logic [23:0] midi_event_packet,
    output logic [31:0] adsr_config,
    output logic [4:0] firmware_status,
    output logic [7:0] master_vol,
    output logic [1:0] arp_mode,
    output logic [7:0] arp_rate_div,

    input logic  S_AXI_ACLK,
    input logic  S_AXI_ARESETN,
    input logic [C_S_AXI_ADDR_WIDTH-1 : 0] S_AXI_AWADDR,
    input logic [2 : 0] S_AXI_AWPROT,
    input logic  S_AXI_AWVALID,
    output logic  S_AXI_AWREADY,
    input logic [C_S_AXI_DATA_WIDTH-1 : 0] S_AXI_WDATA,
    input logic [(C_S_AXI_DATA_WIDTH/8)-1 : 0] S_AXI_WSTRB,
    input logic  S_AXI_WVALID,
    output logic  S_AXI_WREADY,
    output logic [1 : 0] S_AXI_BRESP,
    output logic  S_AXI_BVALID,
    input logic  S_AXI_BREADY,
    input logic [C_S_AXI_ADDR_WIDTH-1 : 0] S_AXI_ARADDR,
    input logic [2 : 0] S_AXI_ARPROT,
    input logic  S_AXI_ARVALID,
    output logic  S_AXI_ARREADY,
    output logic [C_S_AXI_DATA_WIDTH-1 : 0] S_AXI_RDATA,
    output logic [1 : 0] S_AXI_RRESP,
    output logic  S_AXI_RVALID,
    input logic  S_AXI_RREADY
);

// AXI4-Lite transaction state.
logic  [C_S_AXI_ADDR_WIDTH-1 : 0] 	axi_awaddr;
logic  axi_awready;
logic  axi_wready;
logic  [1 : 0] 	axi_bresp;
logic  axi_bvalid;
logic  [C_S_AXI_ADDR_WIDTH-1 : 0] 	axi_araddr;
logic  axi_arready;
logic  [C_S_AXI_DATA_WIDTH-1 : 0] 	axi_rdata;
logic  [1 : 0] 	axi_rresp;
logic  	axi_rvalid;

// AXI word addressing and synth register map.
// Byte offsets 0x00-0x24 hold the 64-bit software key mask and eight DDS
// tuning words; 0x28-0x38 hold voice control, MIDI event, ADSR, HUD, and synth control.
// In the decoded word-address space, palette entries are 0x800-0x807 and
// frame/DrawX/DrawY readbacks are 0x808-0x80A (AXI byte addresses x4).
localparam integer ADDR_LSB = (C_S_AXI_DATA_WIDTH/32) + 1;
localparam integer OPT_MEM_ADDR_BITS = 11;
localparam integer NUM_WORDS = 1211;
localparam integer PALETTE_ADDR = 12'h800;
localparam integer SYNTH_REGISTER_COUNT = 15;
localparam integer REG_ACTIVE_KEYS_LOW = 0;
localparam integer REG_ACTIVE_KEYS_HIGH = 1;
localparam integer REG_TUNING_FIRST = 2;
localparam integer REG_TUNING_LAST = 9;
localparam integer REG_VOICE_CONTROL = 10;
localparam integer REG_MIDI_EVENT = 11;
localparam integer REG_ADSR_CONFIG = 12;
localparam integer REG_DISPLAY_STATUS = 13;
localparam integer REG_SYNTH_CONTROL = 14;
localparam integer VOICE_GATE_MSB = 7;
localparam integer VOICE_GATE_LSB = 0;
localparam integer WAVE_SELECT_MSB = 9;
localparam integer WAVE_SELECT_LSB = 8;
localparam integer WAVE_OVERRIDE_BIT = 10;
localparam integer ECHO_ENABLE_BIT = 11;
localparam integer FIRMWARE_STATUS_MSB = 4;
localparam integer FIRMWARE_STATUS_LSB = 0;
localparam integer MASTER_VOLUME_MSB = 7;
localparam integer MASTER_VOLUME_LSB = 0;
localparam integer ARP_MODE_MSB = 9;
localparam integer ARP_MODE_LSB = 8;
localparam integer ARP_RATE_MSB = 23;
localparam integer ARP_RATE_LSB = 16;
localparam logic [2:0] MIDI_PACKET_BYTE_STROBES = 3'b111;
logic	 bram_rden;
logic	 slv_reg_wren;
logic [C_S_AXI_DATA_WIDTH-1:0]	 bram_data_out;
integer	 byte_index;
logic	 aw_en;

logic    [OPT_MEM_ADDR_BITS-1:0] addra;
logic    [C_S_AXI_DATA_WIDTH-1:0] douta;
logic    [(C_S_AXI_DATA_WIDTH/8)-1:0] wea;
logic [31:0] slv_regs [0:14];
logic [OPT_MEM_ADDR_BITS:0] axi_write_word_addr;

// Expose control fields to the engine; MIDI event writes are pulses, while
// the other register values remain latched until firmware changes them.
// --- Unpack Control Fields from AXI Slave Registers ---
assign active_keys = {slv_regs[REG_ACTIVE_KEYS_HIGH],
                      slv_regs[REG_ACTIVE_KEYS_LOW]}; // Software piano highlight mask: [87:64] unused, [63:0] software keys
assign tuning_words = {slv_regs[REG_TUNING_LAST],
                       slv_regs[REG_TUNING_LAST-1],
                       slv_regs[REG_TUNING_LAST-2],
                       slv_regs[REG_TUNING_LAST-3],
                       slv_regs[REG_TUNING_LAST-4],
                       slv_regs[REG_TUNING_LAST-5],
                       slv_regs[REG_TUNING_LAST-6],
                       slv_regs[REG_TUNING_FIRST]}; // Eight 32-bit DDS phase increments
assign voice_gate           = slv_regs[REG_VOICE_CONTROL][VOICE_GATE_MSB:VOICE_GATE_LSB];       // 8-bit gate mask: bit [i] holds voice i active
assign wave_sel             = slv_regs[REG_VOICE_CONTROL][WAVE_SELECT_MSB:WAVE_SELECT_LSB];     // 0=Sine, 1=Sawtooth, 2=Square, 3=Acoustic Piano
assign wave_override_enable = slv_regs[REG_VOICE_CONTROL][WAVE_OVERRIDE_BIT];                   // 1 = force preset instead of MIDI program-change state
assign echo_en              = slv_regs[REG_VOICE_CONTROL][ECHO_ENABLE_BIT];                     // 1 = enable the feedback delay tail
assign adsr_config          = slv_regs[REG_ADSR_CONFIG];                                        // packed [31:24]=Release, [23:16]=Sustain, [15:8]=Decay, [7:0]=Attack
assign firmware_status      = slv_regs[REG_DISPLAY_STATUS][FIRMWARE_STATUS_MSB:FIRMWARE_STATUS_LSB]; // octave and UI mode flags shown on top HUD
assign master_vol           = slv_regs[REG_SYNTH_CONTROL][MASTER_VOLUME_MSB:MASTER_VOLUME_LSB]; // 0..255 gain; boots at 184 for DAC headroom
assign arp_mode             = slv_regs[REG_SYNTH_CONTROL][ARP_MODE_MSB:ARP_MODE_LSB];           // 0=Off, 1=Up, 2=Down, 3=Up-Down
assign arp_rate_div         = slv_regs[REG_SYNTH_CONTROL][ARP_RATE_MSB:ARP_RATE_LSB];           // hardware arpeggiator step divider

// Single-cycle pulse when MicroBlaze writes a 3-byte MIDI event packet to REG_MIDI_EVENT
assign midi_event_valid =
    slv_reg_wren && (axi_write_word_addr == REG_MIDI_EVENT) &&
    (S_AXI_WSTRB[2:0] == MIDI_PACKET_BYTE_STROBES);
assign midi_event_packet = S_AXI_WDATA[23:0]; // {status, data1, data2}

// AXI4-Lite slave interface outputs

assign S_AXI_AWREADY	= axi_awready;
assign S_AXI_WREADY	= axi_wready;
assign S_AXI_BRESP	= axi_bresp;
assign S_AXI_BVALID	= axi_bvalid;
assign S_AXI_ARREADY = axi_arready;
assign S_AXI_RDATA	= axi_rdata;
assign S_AXI_RRESP	= axi_rresp;
assign S_AXI_RVALID	= axi_rvalid;

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_awready <= 1'b0;
      aw_en <= 1'b1;
    end 
  else
    begin    
      if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en)
        begin
          axi_awready <= 1'b1;
          aw_en <= 1'b0;
        end
        else if (S_AXI_BREADY && axi_bvalid)
            begin
              aw_en <= 1'b1;
              axi_awready <= 1'b0;
            end
      else           
        begin
          axi_awready <= 1'b0;
        end
    end 
end       

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_awaddr <= 0;
    end 
  else
    begin    
      if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en)
        begin
          axi_awaddr <= S_AXI_AWADDR;
        end
    end 
end       

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_wready <= 1'b0;
    end 
  else
    begin    
      if (~axi_wready && S_AXI_WVALID && S_AXI_AWVALID && aw_en )
        begin
          axi_wready <= 1'b1;
        end
      else
        begin
          axi_wready <= 1'b0;
        end
    end 
end       

// AXI writes are accepted only after address and data are both present; WSTRB
// then updates selected bytes in either control state or the palette bank.
// Accept writes to synth registers and palette RAM, honoring byte strobes.
assign slv_reg_wren = axi_awready && S_AXI_AWVALID &&
                      axi_wready && S_AXI_WVALID;

assign axi_write_word_addr = axi_awaddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB];

always_ff @( posedge S_AXI_ACLK )
begin
    if (S_AXI_ARESETN == 1'b0) begin
        for (int i = 0; i < 8; i++) begin
            palette_regs[i] <= '0;
        end
    end
    else if (slv_reg_wren && (axi_write_word_addr >= PALETTE_ADDR && axi_write_word_addr <= PALETTE_ADDR + 12'h007))
      begin
        for (byte_index = 0; byte_index <= (C_S_AXI_DATA_WIDTH/8)-1; byte_index = byte_index+1) begin
          if (S_AXI_WSTRB[byte_index]) begin
            palette_regs[axi_write_word_addr[2:0]][(byte_index*8) +: 8] <= S_AXI_WDATA[(byte_index*8) +: 8];
          end
        end
      end
end

always_ff @(posedge S_AXI_ACLK)
begin
    if (S_AXI_ARESETN == 1'b0) begin
        for (int reg_index = 0; reg_index < 15; reg_index = reg_index + 1)
            slv_regs[reg_index] <= '0;
        // Attack is in milliseconds; decay and release are in 10 ms units.
        // This default is 4 ms attack, 180 ms decay, 60% sustain, 200 ms release.
        slv_regs[REG_ADSR_CONFIG] <= 32'h14991204;
        slv_regs[REG_SYNTH_CONTROL] <= 32'h000C00B8;
    end else if (slv_reg_wren &&
                 (axi_write_word_addr < SYNTH_REGISTER_COUNT)) begin
        for (int reg_byte = 0; reg_byte < C_S_AXI_DATA_WIDTH/8; reg_byte = reg_byte + 1) begin
            if (S_AXI_WSTRB[reg_byte])
                slv_regs[axi_write_word_addr[3:0]][(reg_byte*8) +: 8]
                    <= S_AXI_WDATA[(reg_byte*8) +: 8];
        end
    end
end

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_bvalid  <= 0;
      axi_bresp   <= 2'b0;
    end 
  else
    begin    
      if (axi_awready && S_AXI_AWVALID && ~axi_bvalid && axi_wready && S_AXI_WVALID)
        begin
          axi_bvalid <= 1'b1;
          axi_bresp  <= 2'b0; // 'OKAY' response 
        end                   // work error responses in future
      else
        begin
          if (S_AXI_BREADY && axi_bvalid) 
            begin
              axi_bvalid <= 1'b0; 
            end  
        end
    end
end   

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_arready <= 1'b0;
      axi_araddr  <= 32'b0;
    end 
  else
    begin    
      if (~axi_arready && S_AXI_ARVALID)
        begin
          axi_arready <= 1'b1;
          axi_araddr  <= S_AXI_ARADDR;
        end
      else
        begin
          axi_arready <= 1'b0;
        end
    end 
end       

logic read_waiting;

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_rvalid <= 0;
      axi_rresp  <= 0;
      read_waiting <= 0;
    end 
  else
    begin    
      if (axi_arready && S_AXI_ARVALID && ~axi_rvalid && ~read_waiting)
        begin
          read_waiting <= 1'b1;
        end   
      else if (read_waiting)
        begin
          read_waiting <= 1'b0;
          axi_rvalid <= 1'b1;
          axi_rresp  <= 2'b0; // 'OKAY' response
        end
      else if (axi_rvalid && S_AXI_RREADY)
        begin
          axi_rvalid <= 1'b0;
        end                
    end
end    

// Reads take an extra cycle so the RAM-backed palette/text memory and control
// register mux share the same AXI response timing.
// Return control state and service palette reads for VGA.
assign bram_rden = read_waiting;


logic [OPT_MEM_ADDR_BITS:0] axi_read_word_addr;
assign axi_read_word_addr = axi_araddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB];

logic [C_S_AXI_DATA_WIDTH-1:0] current_DrawX;
logic [C_S_AXI_DATA_WIDTH-1:0] current_DrawY;
logic prev_vsync;
logic [31:0] frame_counter;

always_comb
begin
     if (axi_read_word_addr < SYNTH_REGISTER_COUNT)
        bram_data_out = slv_regs[axi_read_word_addr[3:0]];
     else if (axi_read_word_addr >= PALETTE_ADDR && axi_read_word_addr <= PALETTE_ADDR + 12'h007)
        bram_data_out = palette_regs[axi_read_word_addr[2:0]];
     else if (axi_read_word_addr == PALETTE_ADDR + 12'h008)
        bram_data_out = frame_counter;
     else if (axi_read_word_addr == PALETTE_ADDR + 12'h009)
        bram_data_out = current_DrawX;
     else if (axi_read_word_addr == PALETTE_ADDR + 12'h00A)
        bram_data_out = current_DrawY;
     else
        bram_data_out = douta;
end

// Select control-register or palette data for the AXI read response.
always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_rdata  <= 0;
    end 
  else
    begin    
      if (bram_rden)
      begin
            axi_rdata <= bram_data_out;        
      end   
    end
end    


always_ff @( posedge S_AXI_ACLK)
begin
    if (S_AXI_ARESETN == 1'b0)
    begin
        prev_vsync <= 1'b0;
        frame_counter <= 1'b0;
    end
    else 
    begin
        prev_vsync <= vsync;
    if (prev_vsync == 1 && vsync == 0)
        frame_counter <= frame_counter + 1;
    end
end 

always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      current_DrawX <= 32'b0;
      current_DrawY <= 32'b0;
    end
    
  else
    begin
      current_DrawX <= {22'b0, DrawX};
      current_DrawY <= {22'b0, DrawY};
    end
end

assign addra = slv_reg_wren ? axi_write_word_addr : axi_read_word_addr;
assign wea = (slv_reg_wren && (axi_write_word_addr >= 15) &&
              (axi_write_word_addr < NUM_WORDS)) ? S_AXI_WSTRB : 4'b0000;

logic [10:0] bram_addr_offset;
// The display pipeline fetches ahead by 13 cells to compensate for synchronous
// BRAM latency and the pixel mapper's registered coordinates.
assign bram_addr_offset = bram_addr + 11'd13;

blk_mem_gen_0 bram (
  .clka(S_AXI_ACLK),
  .wea(wea),
  .addra(addra),
  .dina(S_AXI_WDATA),
  .douta(douta),
  .clkb(S_AXI_ACLK),
  .web('0),
  .addrb(bram_addr_offset),
  .dinb('0),
  .doutb(doutb)
);


endmodule

