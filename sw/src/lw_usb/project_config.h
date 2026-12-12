/* Board and USB stack configuration shared by all lightweight USB modules. */

#ifndef _project_config_h_
#define _project_config_h_

#include "GenericMacros.h"
#include "GenericTypeDefs.h"
#include "MAX3421E.h"
#include "USB.h"
#include "usb_ch9.h"
#include "transfer.h"
#include "HID.h"
#include "xparameters.h"

#if defined(XPAR_TIMER_USB_AXI_CLOCK_FREQ_HZ)
/* Prefer the timer IP clock when the generated timer peripheral is present. */
#define USB_TIMER_CLOCK_HZ XPAR_TIMER_USB_AXI_CLOCK_FREQ_HZ
#elif defined(XPAR_TMRCTR_0_CLOCK_FREQ_HZ)
/* Fall back to the canonical timer-counter clock definition. */
#define USB_TIMER_CLOCK_HZ XPAR_TMRCTR_0_CLOCK_FREQ_HZ
#elif defined(XPAR_CPU_CORE_CLOCK_FREQ_HZ)
/* The CPU clock is a practical fallback for projects without timer metadata. */
#define USB_TIMER_CLOCK_HZ XPAR_CPU_CORE_CLOCK_FREQ_HZ
#else
/* Retain the board's 100 MHz default when no generated clock symbol exists. */
#define USB_TIMER_CLOCK_HZ 100000000U
#endif

/* Convert the selected peripheral clock to milliseconds for USB timeout logic. */
/* Integer division yields ticks per millisecond; the timer clock must exceed 1 kHz. */
#define USB_TIMER_TICKS_PER_MS (USB_TIMER_CLOCK_HZ / 1000U)

/* USB constants */
/* time in milliseconds */
#define USB_SETTLE_TIME 					200         //Allow attached devices time to stabilize after reset.
#define USB_XFER_TIMEOUT					5000        //Bound token and data waits to prevent an unrecoverable USB poll hang.

#define USB_NAK_LIMIT 200
#define USB_RETRY_LIMIT 3

#endif // _project_config_h
