#include <stdint.h>

#include "lw_usb/GenericMacros.h"
#include "lw_usb/GenericTypeDefs.h"
#include "lw_usb/MAX3421E.h"
#include "lw_usb/USB.h"
#include "lw_usb/usb_ch9.h"
#include "lw_usb/transfer.h"
#include "lw_usb/HID.h"
#include "lw_usb/project_config.h"

#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xtmrctr.h"

#include "midi_engine.h"
#include "synth_hw.h"

typedef struct {
    uint32_t delta_ms;
    uint8_t status;
    uint8_t data1;
    uint8_t data2;
} midi_event_t;

#ifndef XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR
#error "The Vitis platform must define XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR."
#endif
#define BASE_ADDR XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR

#define MIDI_TIMER_TICKS_PER_MS USB_TIMER_TICKS_PER_MS

#if defined(XPAR_AXI_UARTLITE_0_BASEADDR)
#define MIDI_UART_BASEADDR XPAR_AXI_UARTLITE_0_BASEADDR
#elif defined(XPAR_UARTLITE_0_BASEADDR)
#define MIDI_UART_BASEADDR XPAR_UARTLITE_0_BASEADDR
#else
#define MIDI_UART_BASEADDR SYNTH_UART_DEFAULT_BASEADDR
#endif
extern HID_DEVICE hid_device;
extern XTmrCtr Usb_timer;

static BYTE usb_addr = 1;
static uint8_t midi_running_status;
static uint8_t midi_data1;
static uint8_t midi_data_count;
static uint32_t previous_timer_ticks;
static uint64_t elapsed_timer_ticks;
static uint8_t timer_sample_initialized;

static midi_event_t loop_events[SYNTH_LOOP_MAX_EVENTS];
static uint16_t loop_event_count;
static uint16_t loop_record_index;
static uint32_t loop_record_last_ms;
static uint16_t loop_playback_index;
static uint32_t loop_next_event_ms;
static uint8_t loop_recording;
static uint8_t loop_playing;

static uint8_t last_display_status = SYNTH_STATUS_UNINITIALIZED;

static uint8_t previous_usb_notes[SYNTH_USB_KEY_SLOTS] = {
    SYNTH_NO_NOTE, SYNTH_NO_NOTE, SYNTH_NO_NOTE,
    SYNTH_NO_NOTE, SYNTH_NO_NOTE, SYNTH_NO_NOTE
};
static uint8_t previous_keycodes[SYNTH_USB_KEY_SLOTS];
static uint8_t keyboard_echo_enabled;
static uint8_t virtual_sustain_enabled;
static uint8_t current_arp_mode;
static uint8_t previous_octave_down;
static uint8_t previous_octave_up;
static uint8_t previous_key_1;
static uint8_t previous_key_2;
static uint8_t previous_key_3;
static uint8_t previous_backspace;
static uint8_t adsr_stage;

static uint32_t now_ms(void)
{
    uint32_t current_ticks = XTmrCtr_GetValue(&Usb_timer, 0);

    if (!timer_sample_initialized) {
        previous_timer_ticks = current_ticks;
        timer_sample_initialized = 1;
    } else {
        elapsed_timer_ticks += (uint32_t)(current_ticks - previous_timer_ticks);
        previous_timer_ticks = current_ticks;
    }

    return (uint32_t)(elapsed_timer_ticks / MIDI_TIMER_TICKS_PER_MS);
}

static uint8_t time_reached(uint32_t now, uint32_t deadline)
{
    return (uint32_t)(now - deadline) < SYNTH_TIMER_HALF_RANGE;
}

static void synth_update_hud(unsigned int octave_base)
{
    uint8_t mode = SYNTH_DISPLAY_MODE_IDLE;
    uint8_t octave_index;
    uint8_t status;

    if (loop_recording)
        mode = SYNTH_DISPLAY_MODE_RECORDING;
    else if (loop_playing)
        mode = SYNTH_DISPLAY_MODE_LOOP;

    octave_index = (octave_base >= SYNTH_OCTAVE_LOWEST_BASE) ?
                   (uint8_t)((octave_base - SYNTH_OCTAVE_LOWEST_BASE) /
                             SYNTH_OCTAVE_SEMITONES) : 0U;
    status = (uint8_t)((mode << SYNTH_DISPLAY_MODE_SHIFT) |
                       (octave_index & SYNTH_DISPLAY_OCTAVE_MASK));
    if (status != last_display_status) {
        midi_engine_set_display_status(octave_index, mode);
        last_display_status = status;
    }
}

static uint8_t key_was_held(uint8_t keycode)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_keycodes[i] == keycode)
            return 1U;
    }
    return 0U;
}

static int keycode_to_note_offset(BYTE keycode)
{
    switch (keycode) {
    case SYNTH_HID_KEY_A: return 0;
    case SYNTH_HID_KEY_W: return 1;
    case SYNTH_HID_KEY_S: return 2;
    case SYNTH_HID_KEY_E: return 3;
    case SYNTH_HID_KEY_D: return 4;
    case SYNTH_HID_KEY_F: return 5;
    case SYNTH_HID_KEY_T: return 6;
    case SYNTH_HID_KEY_G: return 7;
    case SYNTH_HID_KEY_Y: return 8;
    case SYNTH_HID_KEY_H: return 9;
    case SYNTH_HID_KEY_U: return 10;
    case SYNTH_HID_KEY_J: return 11;
    case SYNTH_HID_KEY_K: return 12;
    case SYNTH_HID_KEY_O: return 13;
    case SYNTH_HID_KEY_L: return 14;
    case SYNTH_HID_KEY_P: return 15;
    case SYNTH_HID_KEY_SEMICOLON: return 16;
    case SYNTH_HID_KEY_APOSTROPHE: return 17;
    default:   return -1;
    }
}

static uint8_t note_in_list(const uint8_t notes[SYNTH_USB_KEY_SLOTS],
                            uint8_t note)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (notes[i] == note)
            return 1U;
    }
    return 0U;
}

static void set_adsr_stage_value(uint8_t stage, uint8_t value)
{
    uint32_t config = midi_engine_get_adsr_config();
    if (stage == 0U)
        config = (config & ~SYNTH_ADSR_ATTACK_MASK) |
                 ((uint32_t)value << SYNTH_ADSR_ATTACK_SHIFT);
    else if (stage == 1U)
        config = (config & ~SYNTH_ADSR_DECAY_MASK) |
                 ((uint32_t)value << SYNTH_ADSR_DECAY_SHIFT);
    else if (stage == 2U)
        config = (config & ~SYNTH_ADSR_SUSTAIN_MASK) |
                 ((uint32_t)value << SYNTH_ADSR_SUSTAIN_SHIFT);
    else
        config = (config & ~SYNTH_ADSR_RELEASE_MASK) |
                 ((uint32_t)value << SYNTH_ADSR_RELEASE_SHIFT);
    midi_engine_set_adsr_config(config);
}

static uint8_t get_adsr_stage_value(uint8_t stage)
{
    uint32_t config = midi_engine_get_adsr_config();
    if (stage == 0U)
        return (uint8_t)((config >> SYNTH_ADSR_ATTACK_SHIFT) &
                         SYNTH_ADSR_BYTE_MASK);
    if (stage == 1U)
        return (uint8_t)((config >> SYNTH_ADSR_DECAY_SHIFT) &
                         SYNTH_ADSR_BYTE_MASK);
    if (stage == 2U)
        return (uint8_t)((config >> SYNTH_ADSR_SUSTAIN_SHIFT) &
                         SYNTH_ADSR_BYTE_MASK);
    return (uint8_t)((config >> SYNTH_ADSR_RELEASE_SHIFT) &
                     SYNTH_ADSR_BYTE_MASK);
}

static void adjust_live_adsr(int delta)
{
    int value = (int)get_adsr_stage_value(adsr_stage) + delta;
    if (value < 0)
        value = 0;
    if (value > 255)
        value = 255;
    set_adsr_stage_value(adsr_stage, (uint8_t)value);
}

static void record_note_event(uint8_t status, uint8_t note, uint8_t velocity)
{
    uint32_t now;
    uint16_t index;

    if (!loop_recording || loop_record_index >= SYNTH_LOOP_MAX_EVENTS)
        return;

    now = now_ms();
    index = loop_record_index;
    loop_events[index].delta_ms = (index == 0U) ? 0U : now - loop_record_last_ms;
    loop_events[index].status = status;
    loop_events[index].data1 = note;
    loop_events[index].data2 = velocity;
    loop_record_last_ms = now;
    loop_record_index++;
    loop_event_count = loop_record_index;
}

static void send_live_note_on(uint8_t note, uint8_t velocity)
{
    midi_note_on(note, velocity);
    record_note_event(SYNTH_MIDI_NOTE_ON, note, velocity);
}

static void send_live_note_off(uint8_t note)
{
    midi_note_off(note);
    record_note_event(SYNTH_MIDI_NOTE_OFF, note, 0U);
}

static void update_usb_notes(const uint8_t current_notes[SYNTH_USB_KEY_SLOTS])
{
    unsigned int i;

    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (current_notes[i] != SYNTH_NO_NOTE &&
            !note_in_list(previous_usb_notes, current_notes[i]))
            send_live_note_on(current_notes[i], 100U);
    }
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_usb_notes[i] != SYNTH_NO_NOTE &&
            !note_in_list(current_notes, previous_usb_notes[i]))
            send_live_note_off(previous_usb_notes[i]);
    }
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i)
        previous_usb_notes[i] = current_notes[i];
}

static void collect_usb_notes(const BOOT_KBD_REPORT *report,
                              unsigned int octave_base,
                              uint8_t notes[SYNTH_USB_KEY_SLOTS])
{
    unsigned int i;
    int note_offset;
    int midi_note;

    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        notes[i] = SYNTH_NO_NOTE;
        note_offset = keycode_to_note_offset(report->keycode[i]);
        if (note_offset >= 0) {
            midi_note = (int)octave_base + note_offset;
            /* Signed arithmetic rejects keys below A0 (MIDI 21) at OCT C0. */
            if (midi_note >= SYNTH_PIANO_FIRST_MIDI_NOTE &&
                midi_note <= SYNTH_PIANO_LAST_MIDI_NOTE)
                notes[i] = (uint8_t)midi_note;
        }
    }
}

static void toggle_loop_recording(void)
{
    if (loop_recording) {
        loop_recording = 0;
        loop_event_count = loop_record_index;
        xil_printf("Loop recording stopped: %u events\r\n", loop_event_count);
    } else {
        loop_playing = 0;
        loop_record_index = 0;
        loop_event_count = 0;
        loop_record_last_ms = now_ms();
        loop_recording = 1;
        xil_printf("Loop recording started\r\n");
    }
}

static void toggle_loop_playback(void)
{
    if (loop_playing) {
        loop_playing = 0;
        midi_all_notes_off();
        xil_printf("Loop playback stopped\r\n");
    } else if (loop_event_count != 0U) {
        loop_playback_index = 0;
        loop_next_event_ms = now_ms();
        loop_playing = 1;
        xil_printf("Loop playback started\r\n");
    } else {
        xil_printf("Loop empty\r\n");
    }
}

static void service_loop(void)
{
    uint32_t now;
    const midi_event_t *event;

    if (!loop_playing)
        return;
    now = now_ms();
    if (!time_reached(now, loop_next_event_ms))
        return;

    if (loop_playback_index >= loop_event_count) {
        loop_playback_index = 0;
        loop_next_event_ms = now;
        return;
    }

    event = &loop_events[loop_playback_index];
    midi_send_packet(event->status, event->data1, event->data2);
    loop_playback_index++;
    if (loop_playback_index >= loop_event_count) {
        loop_playback_index = 0;
        loop_next_event_ms = now;
    } else {
        loop_next_event_ms += loop_events[loop_playback_index].delta_ms;
    }
}

static void synth_handle_midi_byte(uint8_t byte)
{
    uint8_t message;
    uint8_t status;
    uint8_t needed;

    if (byte >= SYNTH_MIDI_REALTIME_MIN)
        return;
    if (byte & SYNTH_MIDI_STATUS_FLAG) {
        midi_data_count = 0;
        if (byte >= SYNTH_MIDI_SYSTEM_STATUS) {
            midi_running_status = 0;
            return;
        }
        midi_running_status = byte;
        return;
    }

    status = midi_running_status;
    if (status == 0U)
        return;
    message = status & SYNTH_MIDI_CHANNEL_MASK;
    needed = ((message == SYNTH_MIDI_PROGRAM_CHANGE) ||
              (message == SYNTH_MIDI_CHANNEL_PRESSURE)) ? 1U : 2U;

    if (midi_data_count == 0U) {
        midi_data1 = byte & SYNTH_MIDI_DATA_MASK;
        midi_data_count = 1U;
        if (needed == 1U) {
            if (message == SYNTH_MIDI_PROGRAM_CHANGE) {
                midi_engine_use_midi_program();
                if (midi_data1 == SYNTH_MIDI_PROGRAM_PIANO) {
                    midi_engine_set_adsr_config(MIDI_ADSR_PIANO_CONFIG);
                    midi_engine_set_echo_enabled(0U);
                    keyboard_echo_enabled = 0;
                } else {
                    midi_engine_set_adsr_config(MIDI_ADSR_DEFAULT_CONFIG);
                }
                midi_program_change(midi_data1);
            }
            midi_data_count = 0U;
        }
        return;
    }

    midi_data_count = 0U;
    if (message == SYNTH_MIDI_NOTE_OFF) {
        midi_note_off(midi_data1);
        record_note_event(SYNTH_MIDI_NOTE_OFF, midi_data1,
                          byte & SYNTH_MIDI_DATA_MASK);
    } else if (message == SYNTH_MIDI_NOTE_ON) {
        if ((byte & SYNTH_MIDI_DATA_MASK) == 0U) {
            midi_note_off(midi_data1);
            record_note_event(SYNTH_MIDI_NOTE_OFF, midi_data1, 0U);
        } else {
            midi_note_on(midi_data1, byte & SYNTH_MIDI_DATA_MASK);
            record_note_event(SYNTH_MIDI_NOTE_ON, midi_data1,
                              byte & SYNTH_MIDI_DATA_MASK);
        }
    } else if (message == SYNTH_MIDI_CONTROL_CHANGE) {
        if (midi_data1 == SYNTH_MIDI_CC_ALL_SOUND_OFF ||
            midi_data1 == SYNTH_MIDI_CC_ALL_NOTES_OFF)
            midi_all_notes_off();
        else if (midi_data1 == SYNTH_MIDI_CC_VOLUME) {
            uint16_t volume = (uint16_t)(byte & SYNTH_MIDI_DATA_MASK);
            midi_engine_set_master_volume(
                (uint8_t)((volume * 255U + 63U) / 127U));
        } else if (midi_data1 == SYNTH_MIDI_CC_ARPEGGIATOR) {
            current_arp_mode = (byte & SYNTH_MIDI_DATA_MASK) >> 5;
            midi_engine_set_arp_mode(current_arp_mode);
        } else if (midi_data1 == SYNTH_MIDI_CC_ATTACK) {
            uint8_t attack =
                (uint8_t)(((uint16_t)(byte & SYNTH_MIDI_DATA_MASK) *
                           255U + 63U) / 127U);
            set_adsr_stage_value(0U, attack);
        } else if (midi_data1 == SYNTH_MIDI_CC_DECAY) {
            uint8_t decay =
                (uint8_t)(((uint16_t)(byte & SYNTH_MIDI_DATA_MASK) *
                           255U + 63U) / 127U);
            set_adsr_stage_value(1U, decay);
        } else if (midi_data1 == SYNTH_MIDI_CC_SUSTAIN_LEVEL) {
            uint8_t sustain =
                (uint8_t)(((uint16_t)(byte & SYNTH_MIDI_DATA_MASK) *
                           255U + 63U) / 127U);
            set_adsr_stage_value(2U, sustain);
        } else if (midi_data1 == SYNTH_MIDI_CC_RELEASE) {
            uint8_t release =
                (uint8_t)(((uint16_t)(byte & SYNTH_MIDI_DATA_MASK) *
                           255U + 63U) / 127U);
            set_adsr_stage_value(3U, release);
        } else {
            midi_send_packet(status, midi_data1,
                             byte & SYNTH_MIDI_DATA_MASK);
        }
    } else if (message == SYNTH_MIDI_PITCH_BEND) {
        midi_pitch_bend((uint16_t)(((byte & SYNTH_MIDI_DATA_MASK) << 7) |
                                   midi_data1));
    }
}

static void service_uart_midi(void)
{
    while ((Xil_In32(MIDI_UART_BASEADDR + SYNTH_UART_STATUS_OFFSET) &
            SYNTH_UART_RX_VALID) != 0U) {
        synth_handle_midi_byte(
            (uint8_t)Xil_In32(MIDI_UART_BASEADDR +
                              SYNTH_UART_RX_FIFO_OFFSET));
    }
}

static BYTE get_keyboard_device(void)
{
    BYTE i;
    BYTE rcode;
    BYTE device = SYNTH_USB_NO_DEVICE;
    BYTE tmpbyte;
    DEV_RECORD *entry;

    for (i = 1; i < USB_NUMDEVICES; ++i) {
        entry = GetDevtable(i);
        if (entry->epinfo != NULL)
            device = entry->devclass;
    }

    rcode = XferGetIdle(usb_addr, 0, hid_device.interface, 0, &tmpbyte);
    if (rcode != 0)
        xil_printf("GetIdle error: %x\r\n", rcode);
    rcode = XferGetProto(usb_addr, 0, hid_device.interface, &tmpbyte);
    if (rcode == 0)
        rcode = XferSetProto(usb_addr, 0, hid_device.interface, BOOT_PROTOCOL);
    if (rcode != 0)
        xil_printf("Set boot protocol error: %x\r\n", rcode);
    else
        xil_printf("USB keyboard boot protocol active\r\n");
    return device;
}

static void synth_apply_preset(uint8_t preset)
{
    const char *name;

    midi_engine_set_waveform(preset);
    midi_engine_set_adsr_config(
        (preset == SYNTH_PRESET_ACOUSTIC_PIANO) ?
        MIDI_ADSR_PIANO_CONFIG : MIDI_ADSR_DEFAULT_CONFIG);
    midi_engine_set_echo_enabled(0U);
    keyboard_echo_enabled = 0U;

    switch (preset) {
    case SYNTH_PRESET_SINE:
        name = "Sine";
        break;
    case SYNTH_PRESET_SAWTOOTH:
        name = "Sawtooth";
        break;
    case SYNTH_PRESET_SQUARE:
        name = "Square";
        break;
    default:
        name = "Acoustic Piano";
        break;
    }
    xil_printf("Waveform: %s\r\n", name);
}

static void synth_handle_usb_controls(const BOOT_KBD_REPORT *report)
{
    BYTE keycode;
    unsigned int i;
    uint8_t down;

    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        keycode = report->keycode[i];
        down = key_was_held(keycode);
        if (keycode == SYNTH_HID_KEY_1 && !down) {
            synth_apply_preset(SYNTH_PRESET_SINE);
        } else if (keycode == SYNTH_HID_KEY_2 && !down) {
            synth_apply_preset(SYNTH_PRESET_SAWTOOTH);
        } else if (keycode == SYNTH_HID_KEY_3 && !down) {
            synth_apply_preset(SYNTH_PRESET_SQUARE);
        } else if (keycode == SYNTH_HID_KEY_4 && !down) {
            synth_apply_preset(SYNTH_PRESET_ACOUSTIC_PIANO);
        } else if (keycode == SYNTH_HID_KEY_5 && !down) {
            keyboard_echo_enabled = !keyboard_echo_enabled;
            midi_engine_set_echo_enabled(keyboard_echo_enabled);
            xil_printf("Echo: %s\r\n",
                       keyboard_echo_enabled ? "on" : "off");
        } else if (keycode == SYNTH_HID_KEY_6 && !down) {
            virtual_sustain_enabled = !virtual_sustain_enabled;
            midi_send_packet(SYNTH_MIDI_CONTROL_CHANGE,
                             SYNTH_MIDI_CC_SUSTAIN,
                             virtual_sustain_enabled ? 127U : 0U);
            xil_printf("Sustain pedal: %s\r\n",
                       virtual_sustain_enabled ? "on" : "off");
        } else if (keycode == SYNTH_HID_KEY_TAB && !down) {
            current_arp_mode =
                (current_arp_mode + 1U) & SYNTH_CONTROL_VALUE_MASK;
            midi_engine_set_arp_mode(current_arp_mode);
            xil_printf("Arpeggiator: %s\r\n",
                       current_arp_mode == 0U ? "off" :
                       current_arp_mode == 1U ? "up" :
                       current_arp_mode == 2U ? "down" : "up-down");
        } else if (keycode == SYNTH_HID_KEY_BACKTICK && !down) {
            /* Backtick cycles which ADSR byte the +/- controls edit. */
            adsr_stage = (adsr_stage + 1U) & SYNTH_CONTROL_VALUE_MASK;
            xil_printf("ADSR edit: %c\r\n",
                       adsr_stage == 0U ? 'A' :
                       adsr_stage == 1U ? 'D' :
                       adsr_stage == 2U ? 'S' : 'R');
        } else if (keycode == SYNTH_HID_KEY_MINUS && !down) {
            adjust_live_adsr(-6);
        } else if (keycode == SYNTH_HID_KEY_EQUALS && !down) {
            adjust_live_adsr(6);
        } else if (keycode == SYNTH_HID_KEY_F11 && !down) {
            uint8_t volume = midi_engine_get_master_volume();
            volume = (volume > 15U) ? (uint8_t)(volume - 15U) : 0U;
            midi_engine_set_master_volume(volume);
            xil_printf("Master volume: %u\r\n", volume);
        } else if (keycode == SYNTH_HID_KEY_F12 && !down) {
            uint16_t volume =
                (uint16_t)midi_engine_get_master_volume() + 15U;
            if (volume > 255U)
                volume = 255U;
            midi_engine_set_master_volume((uint8_t)volume);
            xil_printf("Master volume: %u\r\n", (unsigned int)volume);
        } else if (keycode == SYNTH_HID_KEY_F9 && !down) {
            toggle_loop_recording();
        } else if (keycode == SYNTH_HID_KEY_F10 && !down) {
            toggle_loop_playback();
        } else if (keycode == SYNTH_HID_KEY_BACKSPACE && !down) {
            virtual_sustain_enabled = 0;
            midi_send_packet(SYNTH_MIDI_CONTROL_CHANGE,
                             SYNTH_MIDI_CC_SUSTAIN, 0U);
            midi_all_notes_off();
            xil_printf("MIDI panic\r\n");
        }
    }
}

static void remember_keyboard_report(const BOOT_KBD_REPORT *report)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i)
        previous_keycodes[i] = report->keycode[i];
}

static void release_usb_notes(void)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_usb_notes[i] != SYNTH_NO_NOTE)
            midi_note_off(previous_usb_notes[i]);
        previous_usb_notes[i] = SYNTH_NO_NOTE;
    }
}

static void synth_hw_init(void)
{
    midi_engine_init(BASE_ADDR);
    midi_engine_set_waveform(SYNTH_PRESET_ACOUSTIC_PIANO);
    midi_engine_set_adsr_config(MIDI_ADSR_PIANO_CONFIG);
    midi_engine_set_echo_enabled(0U);
    midi_engine_set_arp_mode(0U);
    midi_engine_set_arp_rate_div(SYNTH_DEFAULT_ARP_RATE);
    keyboard_echo_enabled = 0U;
    virtual_sustain_enabled = 0U;
    current_arp_mode = 0U;
    adsr_stage = 0U;
    midi_engine_set_display_status(SYNTH_DISPLAY_BOOT_OCTAVE_INDEX,
                                   SYNTH_DISPLAY_MODE_IDLE);
    last_display_status = SYNTH_DISPLAY_BOOT_OCTAVE_INDEX;
    xil_printf("Waveform: Acoustic Piano\r\n");
    MAX3421E_init();
    USB_init();
}

int synth_controller_main(void)
{
    BYTE rcode;
    BYTE device = SYNTH_USB_NO_DEVICE;
    BYTE running = 0;
    BYTE error_reported = 0;
    BYTE error_rollover;
    BOOT_KBD_REPORT report;
    WORD bytes_rd;
    uint8_t current_usb_notes[SYNTH_USB_KEY_SLOTS];
    unsigned int octave_base = SYNTH_OCTAVE_DEFAULT_BASE;
    unsigned int i;
    uint8_t octave_down_now;
    uint8_t octave_up_now;

    synth_hw_init();

    while (1) {
        MAX3421E_Task();
        USB_Task();
        service_uart_midi();
        service_loop();
        synth_update_hud(octave_base);

        if (GetUsbTaskState() == USB_STATE_RUNNING) {
            error_reported = 0;
            if (!running) {
                running = 1;
                device = get_keyboard_device();
            } else if (device == 1) {
                rcode = kbdPoll(&report, &bytes_rd);
                if (rcode == hrNAK)
                    continue;
                if (rcode != 0 || bytes_rd < (WORD)sizeof(report))
                    continue;

                error_rollover = 0;
                for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
                    if (report.keycode[i] == SYNTH_HID_ERROR_ROLLOVER ||
                        report.keycode[i] == SYNTH_HID_POST_FAIL)
                        error_rollover = 1;
                }
                if (error_rollover)
                    continue;

                octave_down_now = 0;
                octave_up_now = 0;
                for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
                    if (report.keycode[i] == SYNTH_HID_KEY_LEFT_BRACKET)
                        octave_down_now = 1;
                    if (report.keycode[i] == SYNTH_HID_KEY_RIGHT_BRACKET)
                        octave_up_now = 1;
                }
                if (octave_down_now && !previous_octave_down &&
                    octave_base >= (SYNTH_OCTAVE_LOWEST_BASE +
                                    SYNTH_OCTAVE_SEMITONES)) {
                    octave_base -= SYNTH_OCTAVE_SEMITONES;
                }
                if (octave_up_now && !previous_octave_up &&
                    octave_base < SYNTH_OCTAVE_HIGHEST_BASE) {
                    octave_base += SYNTH_OCTAVE_SEMITONES;
                }
                previous_octave_down = octave_down_now;
                previous_octave_up = octave_up_now;

                collect_usb_notes(&report, octave_base, current_usb_notes);
                update_usb_notes(current_usb_notes);
                synth_handle_usb_controls(&report);
                remember_keyboard_report(&report);
            }
        } else if (GetUsbTaskState() == USB_STATE_ERROR) {
            if (!error_reported) {
                release_usb_notes();
                for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i)
                    previous_keycodes[i] = 0;
                octave_base = SYNTH_OCTAVE_DEFAULT_BASE;
                xil_printf("USB error state\r\n");
                running = 0;
                device = SYNTH_USB_NO_DEVICE;
                error_reported = 1;
            }
        } else if (running) {
            running = 0;
            device = SYNTH_USB_NO_DEVICE;
            release_usb_notes();
            for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i)
                previous_keycodes[i] = 0;
            octave_base = SYNTH_OCTAVE_DEFAULT_BASE;
            MAX3421E_init();
            USB_init();
        }
    }
}
