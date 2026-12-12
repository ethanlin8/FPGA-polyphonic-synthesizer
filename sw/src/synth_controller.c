/* USB HID and UART MIDI control loop for the MicroBlaze synth application. */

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

#define SYNTH_LOOP_MAX_TRACKS 8U
#define SYNTH_LOOP_TRACK_EVENTS 128U

/* Each event is positioned directly on the shared bar timeline. */
typedef struct {
    uint32_t offset_ms;
    uint8_t status;
    uint8_t data1;
    uint8_t data2;
} midi_event_t;

typedef struct {
    midi_event_t events[SYNTH_LOOP_TRACK_EVENTS];
    uint16_t event_count;
    uint16_t playback_index;
} loop_track_t;

#ifndef XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR
#error "The Vitis platform must define XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR."
#endif
#define BASE_ADDR XPAR_HDMI_TEXT_CONTROLLER_0_AXI_BASEADDR

/* XTmrCtr_0 runs at USB_TIMER_CLOCK_HZ; integer division gives nominal
   milliseconds while the 64-bit accumulator preserves elapsed time over wraps. */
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

static loop_track_t loop_tracks[SYNTH_LOOP_MAX_TRACKS];
static uint8_t loop_track_count;
static uint32_t master_loop_ms;
static uint32_t cycle_start_ms;
static uint32_t record_origin_ms;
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
static uint8_t adsr_stage;

/* Convert wrap-safe timer ticks into milliseconds for recording and playback deadlines. */
static uint32_t now_ms(void)
{
    uint32_t tcsr = XTmrCtr_ReadReg(Usb_timer.BaseAddress, 0, XTC_TCSR_OFFSET);
    uint32_t current_ticks = XTmrCtr_GetValue(&Usb_timer, 0);
    uint32_t load_ticks = XTmrCtr_ReadReg(Usb_timer.BaseAddress, 0, XTC_TLR_OFFSET);
    uint8_t down_count = (tcsr & XTC_CSR_DOWN_COUNT_MASK) != 0U;
    uint32_t sentinel = down_count ? 0xFFFFFFFFU : 0U;
    uint32_t delta_ticks = 0U;
    uint8_t repair_timer =
        ((tcsr & XTC_CSR_ENABLE_TMR_MASK) == 0U) || (load_ticks != sentinel);

    if (!timer_sample_initialized) {
        timer_sample_initialized = 1U;
    } else if (repair_timer && load_ticks != sentinel) {
        /* A borrowed timer interval starts at TLR; unsigned subtraction includes one wrap. */
        delta_ticks = down_count ? (uint32_t)(load_ticks - current_ticks) :
                                   (uint32_t)(current_ticks - load_ticks);
    } else if (timer_sample_initialized) {
        /* Modular subtraction accounts for the free-running counter crossing its limit. */
        delta_ticks = down_count ? (uint32_t)(previous_timer_ticks - current_ticks) :
                                   (uint32_t)(current_ticks - previous_timer_ticks);
    }

    elapsed_timer_ticks += delta_ticks;

    if (repair_timer) {
        /* Restore the timer's original count direction and a full-range reload value. */
        XTmrCtr_SetResetValue(&Usb_timer, 0, sentinel);
        XTmrCtr_SetOptions(&Usb_timer, 0,
                           XTC_AUTO_RELOAD_OPTION |
                           (down_count ? XTC_DOWN_COUNT_OPTION : 0U));
        XTmrCtr_Start(&Usb_timer, 0);
        current_ticks = XTmrCtr_GetValue(&Usb_timer, 0);
    }

    previous_timer_ticks = current_ticks;
    return (uint32_t)(elapsed_timer_ticks / MIDI_TIMER_TICKS_PER_MS);
}

/* Unsigned subtraction exposes deadline expiration even when the timer wraps.
   The half-range comparison is valid for deadlines less than 2^31 ms away. */
static uint8_t time_reached(uint32_t now, uint32_t deadline)
{
    return (uint32_t)(now - deadline) < SYNTH_TIMER_HALF_RANGE;
}

/* Pack octave and recording state for the hardware display with one AXI write on change. */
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

/* Search the last HID report so edge-sensitive controls do not repeat continuously. */
static uint8_t key_was_held(uint8_t keycode)
{
    unsigned int i;
    /* Hardware owns the eight-voice allocator. These passes emit only changed
       note edges, letting the engine reuse released voices and apply sustain. */
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_keycodes[i] == keycode)
            return 1U;
    }
    return 0U;
}

/* Map the piano USB key layout to semitone offsets from the selected octave base. */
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

/* Detect duplicate notes before rebuilding the live keyboard voice set. */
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

/* Replace one ADSR byte in the packed envelope register without disturbing the others. */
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

/* Extract one 8-bit ADSR field for live keyboard adjustment. */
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

/* Clamp live ADSR edits to the unsigned byte range supported by the audio engine. */
static void adjust_live_adsr(int delta)
{
    int value = (int)get_adsr_stage_value(adsr_stage) + delta;
    if (value < 0)
        value = 0;
    if (value > 255)
        value = 255;
    set_adsr_stage_value(adsr_stage, (uint8_t)value);
}

static void loop_append_event(loop_track_t *track, uint32_t offset_ms,
                              uint8_t status, uint8_t note, uint8_t velocity)
{
    midi_event_t *event;

    if (track->event_count >= SYNTH_LOOP_TRACK_EVENTS)
        return;

    event = &track->events[track->event_count++];
    event->offset_ms = offset_ms;
    event->status = status;
    event->data1 = note;
    event->data2 = velocity;
}

/* Stamp base notes from the first onset; overdubs share the running bar phase. */
static void record_note_event(uint8_t status, uint8_t note, uint8_t velocity)
{
    loop_track_t *track;
    uint32_t now;
    uint32_t offset_ms;

    if (!loop_recording || loop_track_count >= SYNTH_LOOP_MAX_TRACKS)
        return;

    track = &loop_tracks[loop_track_count];
    if (track->event_count >= SYNTH_LOOP_TRACK_EVENTS)
        return;
    if (loop_track_count > 0U && master_loop_ms == 0U)
        return;

    now = now_ms();
    if (loop_track_count == 0U) {
        if (track->event_count == 0U) {
            record_origin_ms = now;
            offset_ms = 0U;
        } else {
            offset_ms = now - record_origin_ms;
        }
    } else {
        offset_ms = (now - cycle_start_ms) % master_loop_ms;
    }

    loop_append_event(track, offset_ms, status, note, velocity);
}

/* Send a keyboard note-on and optionally append it to the loop timeline. */
static void send_live_note_on(uint8_t note, uint8_t velocity)
{
    midi_note_on(note, velocity);
    record_note_event(SYNTH_MIDI_NOTE_ON, note, velocity);
}

/* Send a keyboard note-off and optionally append it to the loop timeline. */
static void send_live_note_off(uint8_t note)
{
    midi_note_off(note);
    record_note_event(SYNTH_MIDI_NOTE_OFF, note, 0U);
}

/* Release stale keyboard notes and send new notes in the same stable report order. */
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

/* Convert at most six HID key slots into musical notes around the selected octave. */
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

/* Append closure events without changing the live USB key-edge history. */
static void loop_close_usb_notes(loop_track_t *track, uint32_t offset_ms)
{
    unsigned int i;

    for (i = 0U; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_usb_notes[i] != SYNTH_NO_NOTE)
            loop_append_event(track, offset_ms, SYNTH_MIDI_NOTE_OFF,
                              previous_usb_notes[i], 0U);
    }
}

/* Keep same-time note edges in their recorded order while sorting overdub phases. */
static void loop_sort_track(loop_track_t *track)
{
    uint16_t i;
    uint16_t j;
    midi_event_t event;

    for (i = 1U; i < track->event_count; ++i) {
        event = track->events[i];
        j = i;
        while (j > 0U && track->events[j - 1U].offset_ms > event.offset_ms) {
            track->events[j] = track->events[j - 1U];
            --j;
        }
        track->events[j] = event;
    }
}

/* Return the quiet interval needed to keep the last onset one average beat from beat one. */
static uint32_t loop_estimated_tail_ms(const loop_track_t *track,
                                       uint32_t stop_offset_ms)
{
    uint16_t i;
    uint16_t note_on_count = 0U;
    uint64_t previous_onset_ms = 0U;
    uint64_t total_onset_spacing_ms = 0U;
    uint64_t last_onset_ms = 0U;
    uint32_t last_note_hold_ms;
    uint32_t average_spacing_ms;
    uint32_t hold_end_ms = stop_offset_ms;
    uint8_t last_note;
    uint8_t found_note_off = 0U;
    uint16_t last_note_on_index = 0U;

    for (i = 0U; i < track->event_count; ++i) {
        if (track->events[i].status == SYNTH_MIDI_NOTE_ON) {
            if (note_on_count > 0U)
                total_onset_spacing_ms +=
                    track->events[i].offset_ms - previous_onset_ms;
            previous_onset_ms = track->events[i].offset_ms;
            last_onset_ms = track->events[i].offset_ms;
            last_note = track->events[i].data1;
            last_note_on_index = i;
            note_on_count++;
        }
    }
    if (note_on_count < 2U)
        return 0U;

    for (i = (uint16_t)(last_note_on_index + 1U);
         i < track->event_count; ++i) {
        if (track->events[i].status == SYNTH_MIDI_NOTE_OFF &&
            track->events[i].data1 == last_note) {
            hold_end_ms = track->events[i].offset_ms;
            found_note_off = 1U;
            break;
        }
    }
    if (!found_note_off && hold_end_ms < last_onset_ms)
        hold_end_ms = last_onset_ms;

    last_note_hold_ms = hold_end_ms - (uint32_t)last_onset_ms;
    average_spacing_ms =
        (uint32_t)(total_onset_spacing_ms / (note_on_count - 1U));
    return (average_spacing_ms > last_note_hold_ms) ?
           average_spacing_ms - last_note_hold_ms : 0U;
}

/* F9 starts a base take, locks it as the bar, or commits the next overdub. */
static void toggle_loop_recording(void)
{
    loop_track_t *track;
    uint32_t now;
    uint32_t stop_offset_ms;
    uint32_t last_event_ms;
    uint32_t tail_ms;
    uint32_t phase_ms;
    uint16_t track_index;

    if (loop_track_count >= SYNTH_LOOP_MAX_TRACKS) {
        xil_printf("Loop full (8/8 tracks) - press Backspace to clear\r\n");
        return;
    }

    if (!loop_recording) {
        track = &loop_tracks[loop_track_count];
        track->event_count = 0U;
        track->playback_index = 0U;
        loop_recording = 1U;

        if (loop_track_count == 0U) {
            loop_playing = 0U;
            master_loop_ms = 0U;
            record_origin_ms = 0U;
            xil_printf("Recording track 1/8...\r\n");
        } else {
            loop_playing = 1U;
            xil_printf("Overdubbing track %u/8...\r\n",
                       (unsigned int)loop_track_count + 1U);
        }
        return;
    }

    now = now_ms();
    track = &loop_tracks[loop_track_count];
    if (loop_track_count == 0U) {
        if (track->event_count == 0U) {
            loop_recording = 0U;
            xil_printf("Track 1/8 cancelled (empty)\r\n");
            return;
        }

        stop_offset_ms = now - record_origin_ms;
        last_event_ms = track->events[track->event_count - 1U].offset_ms;
        tail_ms = stop_offset_ms - last_event_ms;
        loop_close_usb_notes(track, stop_offset_ms);

        if (tail_ms < 150U) {
            uint32_t inferred_tail_ms =
                loop_estimated_tail_ms(track, stop_offset_ms);
            if (inferred_tail_ms > tail_ms)
                tail_ms = inferred_tail_ms;
        }

        last_event_ms = track->events[track->event_count - 1U].offset_ms;
        master_loop_ms = last_event_ms + tail_ms;
        if (master_loop_ms <= last_event_ms)
            master_loop_ms = last_event_ms + 1U;
        if (master_loop_ms < 50U)
            master_loop_ms = 50U;

        loop_track_count = 1U;
        loop_recording = 0U;
        loop_playing = 1U;
        cycle_start_ms = now;
        track->playback_index = 0U;
        xil_printf("Track 1 locked (bar=%lu ms)\r\n",
                   (unsigned long)master_loop_ms);
        return;
    }

    if (master_loop_ms == 0U) {
        loop_recording = 0U;
        track->event_count = 0U;
        xil_printf("Overdub cancelled (no base bar)\r\n");
        return;
    }

    phase_ms = (now - cycle_start_ms) % master_loop_ms;
    loop_close_usb_notes(track, phase_ms);
    loop_sort_track(track);

    track->playback_index = 0U;
    while (track->playback_index < track->event_count &&
           track->events[track->playback_index].offset_ms <= phase_ms)
        track->playback_index++;

    track_index = loop_track_count;
    loop_track_count++;
    loop_recording = 0U;
    loop_playing = 1U;
    xil_printf("Track %u/8 added\r\n", (unsigned int)track_index + 1U);
}

/* Start or stop loop playback while retaining the recorded event timeline. */
static void toggle_loop_playback(void)
{
    uint8_t i;

    if (loop_recording) {
        loop_recording = 0U;
        if (loop_track_count < SYNTH_LOOP_MAX_TRACKS) {
            loop_tracks[loop_track_count].event_count = 0U;
            loop_tracks[loop_track_count].playback_index = 0U;
        }
        if (loop_track_count == 0U)
            master_loop_ms = 0U;
    }

    if (loop_playing) {
        loop_playing = 0U;
        midi_all_notes_off();
        xil_printf("Loop playback stopped\r\n");
    } else if (loop_track_count > 0U) {
        cycle_start_ms = now_ms();
        for (i = 0U; i < loop_track_count; ++i)
            loop_tracks[i].playback_index = 0U;
        loop_playing = 1U;
        xil_printf("Loop playback started\r\n");
    } else {
        xil_printf("Loop empty\r\n");
    }
}

/* Dispatch recorded events as wall-clock deadlines are reached during playback. */
static void service_loop(void)
{
    uint32_t now;
    uint8_t track_index;
    loop_track_t *track;
    midi_event_t *event;

    if (!loop_playing || loop_track_count == 0U || master_loop_ms == 0U)
        return;

    now = now_ms();
    while (time_reached(now, cycle_start_ms + master_loop_ms)) {
        cycle_start_ms += master_loop_ms;
        for (track_index = 0U; track_index < loop_track_count; ++track_index)
            loop_tracks[track_index].playback_index = 0U;
    }

    for (track_index = 0U; track_index < loop_track_count; ++track_index) {
        track = &loop_tracks[track_index];
        while (track->playback_index < track->event_count) {
            event = &track->events[track->playback_index];
            if (!time_reached(now, cycle_start_ms + event->offset_ms))
                break;
            midi_send_packet(event->status, event->data1, event->data2);
            track->playback_index++;
        }
    }
}

/* Backspace clears all layers while leaving live-key edge tracking intact. */
static void loop_clear_all(void)
{
    uint8_t i;

    loop_recording = 0U;
    loop_playing = 0U;
    loop_track_count = 0U;
    master_loop_ms = 0U;
    cycle_start_ms = 0U;
    record_origin_ms = 0U;
    for (i = 0U; i < SYNTH_LOOP_MAX_TRACKS; ++i) {
        loop_tracks[i].event_count = 0U;
        loop_tracks[i].playback_index = 0U;
    }
}

/* Parse MIDI status bytes, running status, 14-bit bend, and real-time status/control bytes. */
static void synth_handle_midi_byte(uint8_t byte)
{
    uint8_t message;
    uint8_t status;
    uint8_t needed;

    /* Realtime bytes may interleave any MIDI message and do not consume its
       data-byte count; system-common status cancels channel running status. */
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
        /* Voice allocation, note lifetime, damper sustain, and the arpeggiator
           run in the FPGA engine; firmware translates standard MIDI CCs into
           its AXI controls or forwards unhandled controller packets unchanged. */
        if (midi_data1 == SYNTH_MIDI_CC_ALL_SOUND_OFF ||
            midi_data1 == SYNTH_MIDI_CC_ALL_NOTES_OFF)
            midi_all_notes_off();
        else if (midi_data1 == SYNTH_MIDI_CC_VOLUME) {
            uint16_t volume = (uint16_t)(byte & SYNTH_MIDI_DATA_MASK);
            midi_engine_set_master_volume(
                (uint8_t)((volume * 255U + 63U) / 127U));
        } else if (midi_data1 == SYNTH_MIDI_CC_ARPEGGIATOR) {
            /* CC14 maps its upper two value bits onto off/up/down/up-down. */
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

/* AXI UART Lite exposes RX-valid at base+0x08 and the byte FIFO at base+0x00.
   Drain available bytes, but leave USB polling and loop deadlines nonblocking. */
static void service_uart_midi(void)
{
    while ((Xil_In32(MIDI_UART_BASEADDR + SYNTH_UART_STATUS_OFFSET) &
            SYNTH_UART_RX_VALID) != 0U) {
        synth_handle_midi_byte(
            (uint8_t)Xil_In32(MIDI_UART_BASEADDR +
                              SYNTH_UART_RX_FIFO_OFFSET));
    }
}

/* Return the enumerated keyboard slot or indicate that no keyboard is available. */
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

/* Apply waveform, master volume, and ADSR preset values as one coordinated change. */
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

/* Translate edge-triggered HID keys into synth controls, octave, ADSR, and echo actions. */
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
            /* A boot-keyboard key toggles the same MIDI CC64 damper state as
               a physical pedal; note-off voices remain gated in the engine. */
            virtual_sustain_enabled = !virtual_sustain_enabled;
            midi_send_packet(SYNTH_MIDI_CONTROL_CHANGE,
                             SYNTH_MIDI_CC_SUSTAIN,
                             virtual_sustain_enabled ? 127U : 0U);
            xil_printf("Sustain pedal: %s\r\n",
                       virtual_sustain_enabled ? "on" : "off");
        } else if (keycode == SYNTH_HID_KEY_TAB && !down) {
            /* The mode cycles through the RTL's four held-note traversal orders. */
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
            loop_clear_all();
            xil_printf("MIDI panic + loop cleared\r\n");
        }
    }
}

static void remember_keyboard_report(const BOOT_KBD_REPORT *report)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i)
        previous_keycodes[i] = report->keycode[i];
}

/* Silence currently tracked keyboard notes before an application reset or shutdown. */
static void release_usb_notes(void)
{
    unsigned int i;
    for (i = 0; i < SYNTH_USB_KEY_SLOTS; ++i) {
        if (previous_usb_notes[i] != SYNTH_NO_NOTE)
            midi_note_off(previous_usb_notes[i]);
        previous_usb_notes[i] = SYNTH_NO_NOTE;
    }
}

/* Synchronize AXI defaults, MIDI engine state, and USB/keyboard timer dependencies. */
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

    /* Prime the Channel 0 timer baseline after USB init finishes configuring Usb_timer. */
    (void)now_ms();
}

/* Run the board application's USB polling, UART MIDI, loop, and keyboard control loop. */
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
                /* Boot reports carry six simultaneous key slots. Ignore NAKs,
                   short reads, and rollover/error usages rather than turning
                   an incomplete report into spurious note-off edges. */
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
