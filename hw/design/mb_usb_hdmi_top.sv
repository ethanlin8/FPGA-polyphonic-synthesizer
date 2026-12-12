//-------------------------------------------------------------------------
// Top-level board wrapper: connects the MicroBlaze block design to USB,
// UART, HDMI, audio, seven-segment displays, LEDs, and the 100 MHz clock.
//-------------------------------------------------------------------------
//    mb_usb_hdmi_top.sv                                                 --
//    Zuofu Cheng                                                        --
//    2-29-24                                                            --
//    10-14-25                                                           --
//                                                                       --
//    Fall 2025 Distribution                                           --
//                                                                       --
//    For use with ECE 385 USB + HDMI                                    --
//    University of Illinois ECE Department                              --
//-------------------------------------------------------------------------


module mb_usb_hdmi_top(
    input logic Clk,                // Board clock supplied by the USB/HDMI block design.
    input logic reset_rtl_0,        // Active-high board reset, inverted where the IP expects active-low reset.
    
    //USB interrupt and host SPI interface
    // MAX3421E interrupt, reset, and SPI pins connect to the external host controller.
    input logic [0:0] gpio_usb_int_tri_i,
    output logic gpio_usb_rst_tri_o,
    input logic usb_spi_miso,
    output logic usb_spi_mosi,
    output logic usb_spi_sclk,
    output logic usb_spi_ss,
    
    //UART bridge
    // Incoming and outgoing serial bytes carry external MIDI traffic.
    input logic uart_rtl_0_rxd,
    output logic uart_rtl_0_txd,
    
    //Differential HDMI TMDS lanes
    // Differential clock and data pairs are driven by the HDMI transmitter.
    output logic hdmi_tmds_clk_n,
    output logic hdmi_tmds_clk_p,
    output logic [2:0]hdmi_tmds_data_n,
    output logic [2:0]hdmi_tmds_data_p,

    // Mono Sigma-Delta audio is duplicated to both analog jack pins.
    output logic audio_l,
    output logic audio_r,
    output logic [7:0] hex_segA,
    output logic [3:0] hex_gridA,
    output logic [7:0] hex_segB,
    output logic [3:0] hex_gridB,
    output logic [2:0] rgb0,
    output logic [2:0] rgb1
);

    logic reset_ah;                 // Local reset polarity for this wrapper.
    logic [31:0] keycode0_gpio, keycode1_gpio; // Six-key HID reports exposed in two GPIO words.
    logic audio_pwm;                // Pulse-width/Sigma-Delta stream returned by the block design.
    
    // The exported board reset is active high; the generated block design expects active low.
    assign reset_ah = reset_rtl_0;  // Keep the reset polarity explicit for downstream ports.
    
    // Keep board-facing names local and let the generated block design own the peripheral wiring.
    mb_block mb_block_i (
        .clk_100MHz(Clk),
        .gpio_usb_int_tri_i(gpio_usb_int_tri_i),
        .gpio_usb_keycode_0_tri_o(keycode0_gpio),
        .gpio_usb_keycode_1_tri_o(keycode1_gpio),
        .gpio_usb_rst_tri_o(gpio_usb_rst_tri_o),
        .reset_rtl_0(~reset_ah), //Block designs expect active low reset, all other modules are active high
        .uart_rtl_0_rxd(uart_rtl_0_rxd),
        .uart_rtl_0_txd(uart_rtl_0_txd),
        .usb_spi_miso(usb_spi_miso),
        .usb_spi_mosi(usb_spi_mosi),
        .usb_spi_sclk(usb_spi_sclk),
        .usb_spi_ss(usb_spi_ss),
        .HDMI_0_tmds_clk_n(hdmi_tmds_clk_n),
        .HDMI_0_tmds_clk_p(hdmi_tmds_clk_p),
        .HDMI_0_tmds_data_n(hdmi_tmds_data_n),
        .HDMI_0_tmds_data_p(hdmi_tmds_data_p),
        .audio_out_0(audio_pwm),
        .hex_segA(hex_segA),
        .hex_gridA(hex_gridA),
        .hex_segB(hex_segB),
        .hex_gridB(hex_gridB),
        .rgb0(rgb0),
        .rgb1(rgb1)
    );

    // The board's audio jack is stereo, while the synth produces a mono bitstream.
    assign audio_l = audio_pwm;
    assign audio_r = audio_pwm;
    
endmodule
