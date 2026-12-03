#ifndef MIDI_ENGINE_H
#define MIDI_ENGINE_H

#include <stdint.h>

/* Packed as [31:24]=release/10 ms, [23:16]=sustain, [15:8]=decay/10 ms,
 * [7:0]=attack/ms. Piano: 400 ms release, 0 sustain, 1.8 s decay, 11 ms attack.
 */
#define MIDI_ADSR_DEFAULT_CONFIG 0x14991204U
#define MIDI_ADSR_PIANO_CONFIG 0x2800B40BU

void midi_engine_init(uint32_t base_addr);
void midi_send_packet(uint8_t status, uint8_t data1, uint8_t data2);
void midi_note_on(uint8_t note, uint8_t velocity);
void midi_note_off(uint8_t note);
void midi_pitch_bend(uint16_t bend_value);
void midi_program_change(uint8_t program);
void midi_all_notes_off(void);
void midi_engine_set_waveform(uint8_t wave_sel);
void midi_engine_set_echo_enabled(uint8_t enabled);
void midi_engine_set_master_volume(uint8_t volume);
uint8_t midi_engine_get_master_volume(void);
void midi_engine_set_arp_mode(uint8_t mode);
void midi_engine_set_arp_rate_div(uint8_t rate_div);
void midi_engine_use_midi_program(void);
void midi_engine_set_adsr_config(uint32_t config);
uint32_t midi_engine_get_adsr_config(void);
void midi_engine_set_display_status(uint8_t octave_index, uint8_t mode);

#endif
