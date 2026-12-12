/* AXI register shadows and MIDI event packing for the MicroBlaze synthesizer firmware. */

#include "midi_engine.h"

#include "xil_io.h"

/* These shadows retain untouched fields while one control word is updated at a time. */
static uint32_t midi_base_addr;
static uint32_t control_shadow;
static uint32_t synth_control_shadow;
static uint32_t adsr_shadow;
static uint8_t master_volume;

void midi_engine_init(uint32_t base_addr)
{
    /* AXI word offsets are byte addresses; the BSP MMIO helper performs the
       32-bit transaction at base + the register's byte offset. */
    midi_base_addr = base_addr;
    control_shadow = 0;
    /* 184/255 leaves calibrated headroom for full polyphonic chords. */
    synth_control_shadow = (SYNTH_DEFAULT_ARP_RATE << SYNTH_ARP_RATE_SHIFT) |
                           SYNTH_DEFAULT_MASTER_VOLUME;
    master_volume = SYNTH_DEFAULT_MASTER_VOLUME;
    adsr_shadow = 0U;
    Xil_Out32(midi_base_addr + SYNTH_REG_SYNTH_CONTROL, synth_control_shadow);
}

void midi_send_packet(uint8_t status, uint8_t data1, uint8_t data2)
{
    /* The hardware event register consumes {status, data1, data2} in bits
       [23:0]; a full-word write also produces its one-cycle valid strobe. */
    uint32_t packet = ((uint32_t)status << 16) |
                      ((uint32_t)data1 << 8) |
                      (uint32_t)data2;
    Xil_Out32(midi_base_addr + SYNTH_REG_MIDI_EVENT, packet);
}

void midi_note_on(uint8_t note, uint8_t velocity)
{
    /* Note-on starts a synth voice and supplies the velocity for amplitude scaling. */
    midi_send_packet(SYNTH_MIDI_NOTE_ON, note, velocity);
}

void midi_note_off(uint8_t note)
{
    /* Note-off releases matching voice state and permits sustain/ADSR handling. */
    midi_send_packet(SYNTH_MIDI_NOTE_OFF, note, 0U);
}

void midi_pitch_bend(uint16_t bend_value)
{
    /* Clip to the MIDI 14-bit range before splitting the value into the two data bytes. */
    bend_value &= SYNTH_MIDI_PITCH_BEND_MASK;
    midi_send_packet(SYNTH_MIDI_PITCH_BEND,
                     (uint8_t)(bend_value & SYNTH_MIDI_DATA_MASK),
                     (uint8_t)((bend_value >> 7) & SYNTH_MIDI_DATA_MASK));
}

void midi_program_change(uint8_t program)
{
    midi_send_packet(SYNTH_MIDI_PROGRAM_CHANGE, program, 0U);
}

void midi_all_notes_off(void)
{
    midi_send_packet(SYNTH_MIDI_CONTROL_CHANGE,
                     SYNTH_MIDI_CC_ALL_NOTES_OFF, 0U);
}

void midi_engine_set_waveform(uint8_t wave_sel)
{
    /* Override MIDI program selection so live controls are reproducible on all voices. */
    control_shadow = (control_shadow & SYNTH_ECHO_ENABLE) |
                     SYNTH_WAVE_OVERRIDE_ENABLE |
                     ((uint32_t)(wave_sel & SYNTH_WAVE_SELECT_VALUE_MASK) <<
                      SYNTH_WAVE_SELECT_SHIFT);
    Xil_Out32(midi_base_addr + SYNTH_REG_VOICE_CONTROL, control_shadow);
}

void midi_engine_set_echo_enabled(uint8_t enabled)
{
    if (enabled)
        control_shadow |= SYNTH_ECHO_ENABLE;
    else
        control_shadow &= ~SYNTH_ECHO_ENABLE;
    Xil_Out32(midi_base_addr + SYNTH_REG_VOICE_CONTROL, control_shadow);
}

void midi_engine_set_master_volume(uint8_t volume)
{
    master_volume = volume;
    synth_control_shadow = (synth_control_shadow & ~SYNTH_MASTER_VOLUME_MASK) |
                           volume;
    Xil_Out32(midi_base_addr + SYNTH_REG_SYNTH_CONTROL, synth_control_shadow);
}

uint8_t midi_engine_get_master_volume(void)
{
    return master_volume;
}

void midi_engine_set_arp_mode(uint8_t mode)
{
    /* Preserve volume and rate while changing the two-bit hardware sequence mode. */
    synth_control_shadow = (synth_control_shadow & ~SYNTH_ARP_MODE_MASK) |
                           ((uint32_t)(mode & SYNTH_CONTROL_VALUE_MASK) <<
                            SYNTH_ARP_MODE_SHIFT);
    Xil_Out32(midi_base_addr + SYNTH_REG_SYNTH_CONTROL, synth_control_shadow);
}

void midi_engine_set_arp_rate_div(uint8_t rate_div)
{
    /* Zero is reserved as an unset value; the RTL uses a nonzero step divider. */
    if (rate_div == 0U)
        rate_div = SYNTH_DEFAULT_ARP_RATE;
    synth_control_shadow = (synth_control_shadow & ~SYNTH_ARP_RATE_MASK) |
                           ((uint32_t)rate_div << SYNTH_ARP_RATE_SHIFT);
    Xil_Out32(midi_base_addr + SYNTH_REG_SYNTH_CONTROL, synth_control_shadow);
}

void midi_engine_use_midi_program(void)
{
    control_shadow &= ~(SYNTH_WAVE_OVERRIDE_ENABLE |
                        SYNTH_WAVE_SELECT_MASK);
    Xil_Out32(midi_base_addr + SYNTH_REG_VOICE_CONTROL, control_shadow);
}

void midi_engine_set_adsr_config(uint32_t config)
{
    adsr_shadow = config;
    Xil_Out32(midi_base_addr + SYNTH_REG_ADSR_CONFIG, config);
}

uint32_t midi_engine_get_adsr_config(void)
{
    return adsr_shadow;
}

void midi_engine_set_display_status(uint8_t octave_index, uint8_t mode)
{
    uint32_t status = ((uint32_t)(mode & SYNTH_CONTROL_VALUE_MASK) <<
                       SYNTH_DISPLAY_MODE_SHIFT) |
                      (uint32_t)(octave_index & SYNTH_DISPLAY_OCTAVE_MASK);
    Xil_Out32(midi_base_addr + SYNTH_REG_DISPLAY_STATUS, status);
}
