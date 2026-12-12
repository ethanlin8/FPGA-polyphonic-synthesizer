#ifndef SYNTH_HW_H
#define SYNTH_HW_H

#include <stdint.h>

/* AXI4-Lite word offsets for hdmi_text_controller (slv_reg0 through 14). */
/* Offsets are byte addresses: 0x00/0x04 are the software-key mask,
   0x08-0x24 are eight DDS tuning words, and 0x28-0x38 hold voice control,
   MIDI event, ADSR, HUD status, and synth volume/arpeggiator control. */
#define SYNTH_SLV_REG0_OFFSET            0x00U
#define SYNTH_SLV_REG1_OFFSET            0x04U
#define SYNTH_SLV_REG2_OFFSET            0x08U
#define SYNTH_SLV_REG3_OFFSET            0x0CU
#define SYNTH_SLV_REG4_OFFSET            0x10U
#define SYNTH_SLV_REG5_OFFSET            0x14U
#define SYNTH_SLV_REG6_OFFSET            0x18U
#define SYNTH_SLV_REG7_OFFSET            0x1CU
#define SYNTH_SLV_REG8_OFFSET            0x20U
#define SYNTH_SLV_REG9_OFFSET            0x24U
#define SYNTH_SLV_REG10_OFFSET           0x28U
#define SYNTH_SLV_REG11_OFFSET           0x2CU
#define SYNTH_SLV_REG12_OFFSET           0x30U
#define SYNTH_SLV_REG13_OFFSET           0x34U
#define SYNTH_SLV_REG14_OFFSET           0x38U
#define SYNTH_REG_ACTIVE_KEYS_LOW        SYNTH_SLV_REG0_OFFSET
#define SYNTH_REG_ACTIVE_KEYS_HIGH       SYNTH_SLV_REG1_OFFSET
#define SYNTH_REG_TUNING_WORD0           SYNTH_SLV_REG2_OFFSET
#define SYNTH_REG_TUNING_WORD1           SYNTH_SLV_REG3_OFFSET
#define SYNTH_REG_TUNING_WORD2           SYNTH_SLV_REG4_OFFSET
#define SYNTH_REG_TUNING_WORD3           SYNTH_SLV_REG5_OFFSET
#define SYNTH_REG_TUNING_WORD4           SYNTH_SLV_REG6_OFFSET
#define SYNTH_REG_TUNING_WORD5           SYNTH_SLV_REG7_OFFSET
#define SYNTH_REG_TUNING_WORD6           SYNTH_SLV_REG8_OFFSET
#define SYNTH_REG_TUNING_WORD7           SYNTH_SLV_REG9_OFFSET
#define SYNTH_REG_VOICE_CONTROL          SYNTH_SLV_REG10_OFFSET
#define SYNTH_REG_MIDI_EVENT             SYNTH_SLV_REG11_OFFSET
#define SYNTH_REG_ADSR_CONFIG            SYNTH_SLV_REG12_OFFSET
#define SYNTH_REG_DISPLAY_STATUS         SYNTH_SLV_REG13_OFFSET
#define SYNTH_REG_SYNTH_CONTROL          SYNTH_SLV_REG14_OFFSET

/* Voice control at 0x28: eight note gates, two waveform bits, override, echo.
   The synth-control word at 0x38 packs volume, arpeggiator mode, and rate. */
#define SYNTH_VOICE_GATE_MASK            0x000000FFU
#define SYNTH_VOICE_STATUS_WIDTH         8U
#define SYNTH_WAVE_SELECT_SHIFT          8U
#define SYNTH_WAVE_SELECT_MASK           0x00000300U
#define SYNTH_WAVE_SELECT_VALUE_MASK     0x03U
#define SYNTH_WAVE_OVERRIDE_ENABLE       (1U << 10)
#define SYNTH_ECHO_ENABLE                (1U << 11)
#define SYNTH_DISPLAY_OCTAVE_MASK        0x07U
#define SYNTH_DISPLAY_MODE_SHIFT         3U
#define SYNTH_DISPLAY_MODE_MASK          0x18U
#define SYNTH_DISPLAY_STATUS_WIDTH       5U
#define SYNTH_MASTER_VOLUME_MASK         0x000000FFU
#define SYNTH_ARP_MODE_SHIFT             8U
#define SYNTH_ARP_MODE_MASK              0x00000300U
#define SYNTH_ARP_RATE_SHIFT             16U
#define SYNTH_ARP_RATE_MASK              0x00FF0000U
#define SYNTH_SCOPE_SAMPLE_SHIFT         0U
#define SYNTH_SCOPE_SAMPLE_MASK          0x000000FFU
#define SYNTH_SPECTRUM_BAND_COUNT        8U
#define SYNTH_SPECTRUM_BAND_WIDTH        6U
#define SYNTH_SPECTRUM_BAND_MASK         0x3FU
#define SYNTH_SPECTRUM_BAND_SHIFT(band)  ((uint32_t)(band) * SYNTH_SPECTRUM_BAND_WIDTH)
#define SYNTH_CONTROL_VALUE_MASK         0x03U

#define SYNTH_ADSR_ATTACK_SHIFT          0U
#define SYNTH_ADSR_DECAY_SHIFT           8U
#define SYNTH_ADSR_SUSTAIN_SHIFT         16U
#define SYNTH_ADSR_RELEASE_SHIFT         24U
#define SYNTH_ADSR_BYTE_MASK             0xFFU
#define SYNTH_ADSR_ATTACK_MASK           0x000000FFU
#define SYNTH_ADSR_DECAY_MASK            0x0000FF00U
#define SYNTH_ADSR_SUSTAIN_MASK          0x00FF0000U
#define SYNTH_ADSR_RELEASE_MASK          0xFF000000U

/* Preset identifiers match the two-bit wave selector in the voice-control word. */
#define SYNTH_PRESET_SINE                0U
#define SYNTH_PRESET_SAWTOOTH            1U
#define SYNTH_PRESET_SQUARE              2U
#define SYNTH_PRESET_ACOUSTIC_PIANO      3U

#define SYNTH_MIDI_NOTE_OFF              0x80U
#define SYNTH_MIDI_NOTE_ON               0x90U
#define SYNTH_MIDI_CONTROL_CHANGE        0xB0U
#define SYNTH_MIDI_PROGRAM_CHANGE        0xC0U
#define SYNTH_MIDI_PITCH_BEND            0xE0U
#define SYNTH_MIDI_CC_VOLUME             7U
#define SYNTH_MIDI_CC_SUSTAIN            64U
#define SYNTH_MIDI_CC_RELEASE             72U
#define SYNTH_MIDI_CC_ATTACK              73U
#define SYNTH_MIDI_CC_DECAY               75U
#define SYNTH_MIDI_CC_SUSTAIN_LEVEL       79U
#define SYNTH_MIDI_CC_ARPEGGIATOR         14U
#define SYNTH_MIDI_CC_ALL_SOUND_OFF       120U
#define SYNTH_MIDI_CC_ALL_NOTES_OFF       123U
#define SYNTH_MIDI_PROGRAM_PIANO          3U
#define SYNTH_MIDI_CHANNEL_MASK           0xF0U
#define SYNTH_MIDI_DATA_MASK              0x7FU
#define SYNTH_MIDI_PITCH_BEND_MASK        0x3FFFU
#define SYNTH_MIDI_STATUS_FLAG            0x80U
#define SYNTH_MIDI_CHANNEL_PRESSURE       0xD0U
#define SYNTH_MIDI_SYSTEM_STATUS          0xF0U
#define SYNTH_MIDI_REALTIME_MIN           0xF8U

/* AXI UART Lite RX FIFO is at base+0x00; status at base+0x08 exposes RX-valid. */
#define SYNTH_UART_RX_FIFO_OFFSET         0x00U
#define SYNTH_UART_STATUS_OFFSET          0x08U
#define SYNTH_UART_RX_VALID               0x01U
#define SYNTH_UART_DEFAULT_BASEADDR       0x40600000U

/* USB HID Usage IDs from the boot keyboard report, not ASCII key values. */
#define SYNTH_HID_KEY_A                   0x04U
#define SYNTH_HID_KEY_W                   0x1AU
#define SYNTH_HID_KEY_S                   0x16U
#define SYNTH_HID_KEY_E                   0x08U
#define SYNTH_HID_KEY_D                   0x07U
#define SYNTH_HID_KEY_F                   0x09U
#define SYNTH_HID_KEY_T                   0x17U
#define SYNTH_HID_KEY_G                   0x0AU
#define SYNTH_HID_KEY_Y                   0x1CU
#define SYNTH_HID_KEY_H                   0x0BU
#define SYNTH_HID_KEY_U                   0x18U
#define SYNTH_HID_KEY_J                   0x0DU
#define SYNTH_HID_KEY_K                   0x0EU
#define SYNTH_HID_KEY_O                   0x12U
#define SYNTH_HID_KEY_L                   0x0FU
#define SYNTH_HID_KEY_P                   0x13U
#define SYNTH_HID_KEY_SEMICOLON           0x33U
#define SYNTH_HID_KEY_APOSTROPHE          0x34U
#define SYNTH_HID_KEY_1                   0x1EU
#define SYNTH_HID_KEY_2                   0x1FU
#define SYNTH_HID_KEY_3                   0x20U
#define SYNTH_HID_KEY_4                   0x21U
#define SYNTH_HID_KEY_5                   0x22U
#define SYNTH_HID_KEY_6                   0x23U
#define SYNTH_HID_KEY_BACKTICK            0x35U
#define SYNTH_HID_KEY_MINUS               0x2DU
#define SYNTH_HID_KEY_EQUALS              0x2EU
#define SYNTH_HID_KEY_LEFT_BRACKET        0x2FU
#define SYNTH_HID_KEY_RIGHT_BRACKET       0x30U
#define SYNTH_HID_KEY_TAB                 0x2BU
#define SYNTH_HID_KEY_BACKSPACE           0x2AU
#define SYNTH_HID_KEY_F9                  0x42U
#define SYNTH_HID_KEY_F10                 0x43U
#define SYNTH_HID_KEY_F11                 0x44U
#define SYNTH_HID_KEY_F12                 0x45U
#define SYNTH_HID_ERROR_ROLLOVER          0x01U
#define SYNTH_HID_POST_FAIL               0x02U

/* Firmware note inputs span six HID slots; the renderer and engine cover A0-C8. */
#define SYNTH_USB_KEY_SLOTS               6U
#define SYNTH_PIANO_FIRST_MIDI_NOTE       21
#define SYNTH_PIANO_LAST_MIDI_NOTE        108
#define SYNTH_OCTAVE_SEMITONES            12U
#define SYNTH_OCTAVE_LOWEST_BASE          12U
#define SYNTH_OCTAVE_DEFAULT_BASE         60U
#define SYNTH_OCTAVE_HIGHEST_BASE         96U
#define SYNTH_DEFAULT_MASTER_VOLUME       184U
#define SYNTH_DEFAULT_ARP_RATE            12U
#define SYNTH_ARP_MODE_OFF                0U
#define SYNTH_ARP_MODE_UP                 1U
#define SYNTH_ARP_MODE_DOWN               2U
#define SYNTH_ARP_MODE_UP_DOWN            3U
#define SYNTH_DISPLAY_MODE_IDLE           0U
#define SYNTH_DISPLAY_MODE_SONG           1U
#define SYNTH_DISPLAY_MODE_RECORDING      2U
#define SYNTH_DISPLAY_MODE_LOOP           3U
#define SYNTH_DISPLAY_BOOT_OCTAVE_INDEX   2U
#define SYNTH_LOOP_MAX_EVENTS             256U
#define SYNTH_NO_NOTE                     0xFFU
#define SYNTH_USB_NO_DEVICE               0xFFU
#define SYNTH_STATUS_UNINITIALIZED        0xFFU
#define SYNTH_TIMER_HALF_RANGE            0x80000000U

/* Envelope byte order is shared with the AXI register and RTL; attack uses
   milliseconds, while decay and release count 10 ms units in the core. */
/* Packed [31:24]=release/10 ms, [23:16]=sustain, [15:8]=decay/10 ms,
 * [7:0]=attack/ms. */
#define MIDI_ADSR_DEFAULT_CONFIG          0x14991204U
#define MIDI_ADSR_PIANO_CONFIG            0x2800B40BU

#endif
