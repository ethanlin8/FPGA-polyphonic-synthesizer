`timescale 1ns / 1ps

module rtl_board_io_tb;
    logic clk = 1'b0;
    logic reset_n = 1'b0;
    wire [7:0] hex_segA;
    wire [3:0] hex_gridA;
    wire [7:0] hex_segB;
    wire [3:0] hex_gridB;
    wire [2:0] rgb0;
    wire [2:0] rgb1;
    integer wait_cycle;

    always #5 clk = ~clk;

    hdmi_text_controller_v2_0 dut (
        .axi_aclk(clk),
        .axi_aresetn(reset_n),
        .axi_awaddr(16'd0),
        .axi_awprot(3'd0),
        .axi_awvalid(1'b0),
        .axi_awready(),
        .axi_wdata(32'd0),
        .axi_wstrb(4'd0),
        .axi_wvalid(1'b0),
        .axi_wready(),
        .axi_bresp(),
        .axi_bvalid(),
        .axi_bready(1'b0),
        .axi_araddr(16'd0),
        .axi_arprot(3'd0),
        .axi_arvalid(1'b0),
        .axi_arready(),
        .axi_rdata(),
        .axi_rresp(),
        .axi_rvalid(),
        .axi_rready(1'b0),
        .hex_segA(hex_segA),
        .hex_gridA(hex_gridA),
        .hex_segB(hex_segB),
        .hex_gridB(hex_gridB),
        .rgb0(rgb0),
        .rgb1(rgb1)
    );

    task automatic wait_for_scan;
        begin
            for (wait_cycle = 0; wait_cycle < 200; wait_cycle++)
                @(posedge clk);
            #1;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        #1;
        if (dut.master_vol !== 8'd204 || dut.arp_mode !== 2'b00 ||
            dut.arp_rate_div !== 8'd12)
            $fatal(1, "Synth control register reset defaults are incorrect");

        force dut.hw_active_keys = (88'h1 << 39);
        wait_for_scan();
        force dut.seg_scan_digit = 2'd0;
        #1;
        if (hex_segA !== 8'hC6 || hex_gridA !== 4'b1110)
            $fatal(1, "C4 letter digit decode failed: seg=%h grid=%b",
                   hex_segA, hex_gridA);
        force dut.seg_scan_digit = 2'd2;
        #1;
        if (hex_segA !== 8'h99 || hex_gridA !== 4'b1011)
            $fatal(1, "C4 octave digit decode failed: seg=%h grid=%b",
                   hex_segA, hex_gridA);

        force dut.hw_active_keys = (88'h1 << 57);
        wait_for_scan();
        force dut.seg_scan_digit = 2'd0;
        #1;
        if (hex_segA !== 8'h8E)
            $fatal(1, "F#5 letter digit decode failed: %h", hex_segA);
        force dut.seg_scan_digit = 2'd1;
        #1;
        if (hex_segA !== 8'h89)
            $fatal(1, "F#5 sharp digit decode failed: %h", hex_segA);
        force dut.seg_scan_digit = 2'd2;
        #1;
        if (hex_segA !== 8'h92)
            $fatal(1, "F#5 octave digit decode failed: %h", hex_segA);

        force dut.hw_active_keys = 88'd0;
        wait_for_scan();
        force dut.seg_scan_digit = 2'd0;
        #1;
        if (hex_segA !== 8'hBF)
            $fatal(1, "Idle note display did not show a dash: %h", hex_segA);

        force dut.selected_wave = 2'd3;
        force dut.audio_peak_level = 8'd128;
        force dut.led_pwm_phase = 8'd50;
        #1;
        if (rgb0 !== 3'b011 || rgb1 !== 3'b001)
            $fatal(1, "Piano RGB hue/brightness mismatch: rgb0=%b rgb1=%b",
                   rgb0, rgb1);

        force dut.selected_wave = 2'd0;
        force dut.led_pwm_phase = 8'd100;
        #1;
        if (rgb0 !== 3'b110 || rgb1 !== 3'b000)
            $fatal(1, "Sine RGB hue/PWM mismatch: rgb0=%b rgb1=%b",
                   rgb0, rgb1);

        force dut.led_pwm_phase = 8'd200;
        #1;
        if (rgb0 !== 3'b000 || rgb1 !== 3'b000)
            $fatal(1, "RGB PWM did not dim to zero at the end of its cycle");

        $display("PASS: C4/F#5/idle seven-segment decode and RGB PWM");
        $finish;
    end
endmodule

module clk_wiz_0 (
    input wire clk_in1,
    input wire reset,
    output wire clk_out1,
    output wire clk_out2,
    output wire locked
);
    assign clk_out1 = clk_in1;
    assign clk_out2 = clk_in1;
    assign locked = ~reset;
endmodule

module hdmi_tx_0 (
    input wire pix_clk,
    input wire pix_clkx5,
    input wire pix_clk_locked,
    input wire rst,
    input wire [3:0] red,
    input wire [3:0] green,
    input wire [3:0] blue,
    input wire hsync,
    input wire vsync,
    input wire vde,
    input wire [3:0] aux0_din,
    input wire [3:0] aux1_din,
    input wire [3:0] aux2_din,
    input wire ade,
    output wire TMDS_CLK_P,
    output wire TMDS_CLK_N,
    output wire [2:0] TMDS_DATA_P,
    output wire [2:0] TMDS_DATA_N
);
    assign TMDS_CLK_P = 1'b0;
    assign TMDS_CLK_N = 1'b0;
    assign TMDS_DATA_P = 3'b0;
    assign TMDS_DATA_N = 3'b0;
endmodule

module blk_mem_gen_0 (
    input wire clka,
    input wire [3:0] wea,
    input wire [10:0] addra,
    input wire [31:0] dina,
    output wire [31:0] douta,
    input wire clkb,
    input wire [3:0] web,
    input wire [10:0] addrb,
    input wire [31:0] dinb,
    output wire [31:0] doutb
);
    assign douta = 32'd0;
    assign doutb = 32'd0;
endmodule
