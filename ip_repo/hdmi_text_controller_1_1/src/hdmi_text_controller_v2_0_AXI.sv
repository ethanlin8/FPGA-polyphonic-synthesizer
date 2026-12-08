// AXI4-Lite synth control, palette RAM, and VGA readback interface.
// Clock domain: S_AXI_ACLK at 100 MHz. Ports: AXI slave, pixel state, synth controls.
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: ECE-Illinois
// Engineer: Zuofu Cheng
// 
// Create Date: 06/08/2023 12:21:05 PM
// Design Name: 
// Module Name: hdmi_text_controller_v1_0_AXI
// Project Name: ECE 385 - hdmi_text_controller
// Target Devices: 
// Tool Versions: 
// Description: 
// This is a modified version of the Vivado template for an AXI4-Lite peripheral,
// rewritten into SystemVerilog for use with ECE 385.
// 
// Dependencies: 
// 
// Revision:
// Revision 0.02 - File modified to be more consistent with generated template
// Revision 11/18 - Made comments less confusing
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


`timescale 1 ns / 1 ps

module hdmi_text_controller_v2_0_AXI #
(

    // Parameters of Axi Slave Bus Interface S_AXI
    // Modify parameters as necessary for access of full VRAM range

    // Width of S_AXI data bus
    parameter integer C_S_AXI_DATA_WIDTH	= 32,
    // Width of S_AXI address bus
    parameter integer C_S_AXI_ADDR_WIDTH	= 16 //12 bits are needed for 604 registers with 4 bytes per register
)
(
    // Users to add ports here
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
    // User ports ends

    // Global Clock Signal
    input logic  S_AXI_ACLK,
    // Global Reset Signal. This Signal is Active LOW
    input logic  S_AXI_ARESETN,
    // Write address (issued by master, acceped by Slave)
    input logic [C_S_AXI_ADDR_WIDTH-1 : 0] S_AXI_AWADDR,
    // Write channel Protection type. This signal indicates the
        // privilege and security level of the transaction, and whether
        // the transaction is a data access or an instruction access.
    input logic [2 : 0] S_AXI_AWPROT,
    // Write address valid. This signal indicates that the master signaling
        // valid write address and control information.
    input logic  S_AXI_AWVALID,
    // Write address ready. This signal indicates that the slave is ready
        // to accept an address and associated control signals.
    output logic  S_AXI_AWREADY,
    // Write data (issued by master, acceped by Slave) 
    input logic [C_S_AXI_DATA_WIDTH-1 : 0] S_AXI_WDATA,
    // Write strobes. This signal indicates which byte lanes hold
        // valid data. There is one write strobe bit for each eight
        // bits of the write data bus.    
    input logic [(C_S_AXI_DATA_WIDTH/8)-1 : 0] S_AXI_WSTRB,
    // Write valid. This signal indicates that valid write
        // data and strobes are available.
    input logic  S_AXI_WVALID,
    // Write ready. This signal indicates that the slave
        // can accept the write data.
    output logic  S_AXI_WREADY,
    // Write response. This signal indicates the status
        // of the write transaction.
    output logic [1 : 0] S_AXI_BRESP,
    // Write response valid. This signal indicates that the channel
        // is signaling a valid write response.
    output logic  S_AXI_BVALID,
    // Response ready. This signal indicates that the master
        // can accept a write response.
    input logic  S_AXI_BREADY,
    // Read address (issued by master, acceped by Slave)
    input logic [C_S_AXI_ADDR_WIDTH-1 : 0] S_AXI_ARADDR,
    // Protection type. This signal indicates the privilege
        // and security level of the transaction, and whether the
        // transaction is a data access or an instruction access.
    input logic [2 : 0] S_AXI_ARPROT,
    // Read address valid. This signal indicates that the channel
        // is signaling valid read address and control information.
    input logic  S_AXI_ARVALID,
    // Read address ready. This signal indicates that the slave is
        // ready to accept an address and associated control signals.
    output logic  S_AXI_ARREADY,
    // Read data (issued by slave)
    output logic [C_S_AXI_DATA_WIDTH-1 : 0] S_AXI_RDATA,
    // Read response. This signal indicates the status of the
        // read transfer.
    output logic [1 : 0] S_AXI_RRESP,
    // Read valid. This signal indicates that the channel is
        // signaling the required read data.
    output logic  S_AXI_RVALID,
    // Read ready. This signal indicates that the master can
        // accept the read data and response information.
    input logic  S_AXI_RREADY
);

// AXI4LITE signals
// 1. AXI Register Interface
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

// Example-specific design signals
// local parameter for addressing 32 bit / 64 bit C_S_AXI_DATA_WIDTH
// ADDR_LSB is used for addressing 32/64 bit registers/memories
// ADDR_LSB = 2 for 32 bits (n downto 2)
// ADDR_LSB = 3 for 64 bits (n downto 3)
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

// 2. Synth register decoding and status outputs
assign active_keys = {slv_regs[REG_ACTIVE_KEYS_HIGH],
                      slv_regs[REG_ACTIVE_KEYS_LOW]};
assign tuning_words = {slv_regs[REG_TUNING_LAST],
                       slv_regs[REG_TUNING_LAST-1],
                       slv_regs[REG_TUNING_LAST-2],
                       slv_regs[REG_TUNING_LAST-3],
                       slv_regs[REG_TUNING_LAST-4],
                       slv_regs[REG_TUNING_LAST-5],
                       slv_regs[REG_TUNING_LAST-6],
                       slv_regs[REG_TUNING_FIRST]};
assign voice_gate = slv_regs[REG_VOICE_CONTROL]
                           [VOICE_GATE_MSB:VOICE_GATE_LSB];
assign wave_sel = slv_regs[REG_VOICE_CONTROL]
                         [WAVE_SELECT_MSB:WAVE_SELECT_LSB];
assign wave_override_enable =
    slv_regs[REG_VOICE_CONTROL][WAVE_OVERRIDE_BIT];
assign echo_en = slv_regs[REG_VOICE_CONTROL][ECHO_ENABLE_BIT];
assign adsr_config = slv_regs[REG_ADSR_CONFIG];
assign firmware_status = slv_regs[REG_DISPLAY_STATUS]
                                [FIRMWARE_STATUS_MSB:FIRMWARE_STATUS_LSB];
assign master_vol = slv_regs[REG_SYNTH_CONTROL]
                           [MASTER_VOLUME_MSB:MASTER_VOLUME_LSB];
assign arp_mode = slv_regs[REG_SYNTH_CONTROL][ARP_MODE_MSB:ARP_MODE_LSB];
assign arp_rate_div = slv_regs[REG_SYNTH_CONTROL][ARP_RATE_MSB:ARP_RATE_LSB];
assign midi_event_valid =
    slv_reg_wren && (axi_write_word_addr == REG_MIDI_EVENT) &&
    (S_AXI_WSTRB[2:0] == MIDI_PACKET_BYTE_STROBES);
assign midi_event_packet = S_AXI_WDATA[23:0];

// I/O Connections assignments

assign S_AXI_AWREADY	= axi_awready;
assign S_AXI_WREADY	= axi_wready;
assign S_AXI_BRESP	= axi_bresp;
assign S_AXI_BVALID	= axi_bvalid;
assign S_AXI_ARREADY = axi_arready;
assign S_AXI_RDATA	= axi_rdata;
assign S_AXI_RRESP	= axi_rresp;
assign S_AXI_RVALID	= axi_rvalid;
// Implement axi_awready generation
// axi_awready is asserted for one S_AXI_ACLK clock cycle when both
// S_AXI_AWVALID and S_AXI_WVALID are asserted. axi_awready is
// de-asserted when reset is low.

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
          // slave is ready to accept write address when 
          // there is a valid write address and write data
          // on the write address and data bus. This design 
          // expects no outstanding transactions. 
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

// Implement axi_awaddr latching
// This process is used to latch the address when both 
// S_AXI_AWVALID and S_AXI_WVALID are valid. 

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
          // Write Address latching 
          axi_awaddr <= S_AXI_AWADDR;
        end
    end 
end       

// Implement axi_wready generation
// axi_wready is asserted for one S_AXI_ACLK clock cycle when both
// S_AXI_AWVALID and S_AXI_WVALID are asserted. axi_wready is 
// de-asserted when reset is low. 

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
          // slave is ready to accept write data when 
          // there is a valid write address and write data
          // on the write address and data bus. This design 
          // expects no outstanding transactions. 
          axi_wready <= 1'b1;
        end
      else
        begin
          axi_wready <= 1'b0;
        end
    end 
end       

// 3. AXI write handshake and mapped register writes
// Implement memory mapped register select and write logic generation
// The write data is accepted and written to memory mapped registers when
// axi_awready, S_AXI_WVALID, axi_wready and S_AXI_WVALID are asserted. Write strobes are used to
// select byte enables of slave registers while writing.
// These registers are cleared when reset (active low) is applied.
// Slave register write enable is asserted when valid address and data are available
// and the slave is ready to accept the write address and write data.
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

// Implement write response logic generation
// The write response and response valid signals are asserted by the slave 
// when axi_wready, S_AXI_WVALID, axi_wready and S_AXI_WVALID are asserted.  
// This marks the acceptance of address and indicates the status of 
// write transaction.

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
          // indicates a valid write response is available
          axi_bvalid <= 1'b1;
          axi_bresp  <= 2'b0; // 'OKAY' response 
        end                   // work error responses in future
      else
        begin
          if (S_AXI_BREADY && axi_bvalid) 
            //check if bready is asserted while bvalid is high) 
            //(there is a possibility that bready is always asserted high)   
            begin
              axi_bvalid <= 1'b0; 
            end  
        end
    end
end   

// Implement axi_arready generation
// axi_arready is asserted for one S_AXI_ACLK clock cycle when
// S_AXI_ARVALID is asserted. axi_awready is 
// de-asserted when reset (active low) is asserted. 
// The read address is also latched when S_AXI_ARVALID is 
// asserted. axi_araddr is reset to zero on reset assertion.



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
          // indicates that the slave has accepted the valid read address
          axi_arready <= 1'b1;
          // Read address latching
          axi_araddr  <= S_AXI_ARADDR;
        end
      else
        begin
          axi_arready <= 1'b0;
        end
    end 
end       

// Implement axi_arvalid generation
// axi_rvalid is asserted for one S_AXI_ACLK clock cycle when both 
// S_AXI_ARVALID and axi_arready are asserted. The slave registers 
// data are available on the axi_rdata bus at this instance. The 
// assertion of axi_rvalid marks the validity of read data on the 
// bus and axi_rresp indicates the status of read transaction.axi_rvalid 
// is deasserted on reset (active low). axi_rresp and axi_rdata are 
// cleared to zero on reset (active low).  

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
          // handshake occurs on AR channel, but read data is not ready because of 1 clock cycle of bram latency
          read_waiting <= 1'b1;
        end   
      else if (read_waiting)
        begin
          // Valid read data is available at the read data bus
          read_waiting <= 1'b0;
          axi_rvalid <= 1'b1;
          axi_rresp  <= 2'b0; // 'OKAY' response
        end
      else if (axi_rvalid && S_AXI_RREADY)
        begin
          // Read data is accepted by the master
          axi_rvalid <= 1'b0;
        end                
    end
end    

// 4. AXI readback and pixel-memory interface
// Implement memory mapped register select and read logic generation
// Slave register read enable is asserted when valid address is available
// and the slave is ready to accept the read address.
assign bram_rden = read_waiting;


logic [OPT_MEM_ADDR_BITS:0] axi_read_word_addr;
assign axi_read_word_addr = axi_araddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB];

logic [C_S_AXI_DATA_WIDTH-1:0] current_DrawX;
logic [C_S_AXI_DATA_WIDTH-1:0] current_DrawY;
logic prev_vsync;
logic [31:0] frame_counter;

always_comb
begin
      // Address decoding for reading registers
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

// Output register or memory read data
always_ff @( posedge S_AXI_ACLK )
begin
  if ( S_AXI_ARESETN == 1'b0 )
    begin
      axi_rdata  <= 0;
    end 
  else
    begin    
      // When there is a valid read address (S_AXI_ARVALID) with 
      // acceptance of read address by the slave (axi_arready), 
      // output the read dada 
      // this now outputs read data when read_waiting is asserted
      if (bram_rden)
      begin
            axi_rdata <= bram_data_out;        
      end   
    end
end    

// Add user logic here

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
assign bram_addr_offset = bram_addr + 11'd13;

//Block Memory Module
blk_mem_gen_0 bram (
  .clka(S_AXI_ACLK),    // input wire clka
  .wea(wea),      // input wire [3 : 0] wea
  .addra(addra),  // input wire [10 : 0] addra
  .dina(S_AXI_WDATA),    // input wire [31 : 0] dina
  .douta(douta),  // output wire [31 : 0] douta
  .clkb(S_AXI_ACLK),    // input wire clkb
  .web('0),      // input wire [3 : 0] web
  .addrb(bram_addr_offset),  // input wire [10 : 0] addrb
  .dinb('0),    // input wire [31 : 0] dinb
  .doutb(doutb)  // output wire [31 : 0] doutb
);

// User logic ends

endmodule

