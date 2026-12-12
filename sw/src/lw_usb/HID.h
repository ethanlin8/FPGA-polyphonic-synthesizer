/* HID keyboard and mouse report layouts plus the probe and polling API. */

#ifndef _HID_h_
#define _HID_h_

/* HID device structure */
typedef struct {
	BYTE addr;       /* USB bus address assigned during enumeration. */
	BYTE interface;  /* HID interface used for boot reports. */
} HID_DEVICE;
/* Boot mouse report 8 bytes */
/* Button bitmap and signed relative X/Y movement from the last report. */
typedef struct {
//    struct {
//        unsigned one:1;
//        unsigned two:1;
//        unsigned three:1;
//        unsigned :5;
//        } button;
	BYTE button;            /* Boot mouse button bitmap. */
	BYTE Xdispl;            /* Signed X displacement from the last report. */
	BYTE Ydispl;            /* Signed Y displacement from the last report. */
	BYTE bytes3to7[5];      /* Reserved for devices that extend the boot report. */
} BOOT_MOUSE_REPORT;
/* boot keyboard report 8 bytes */
/* Modifier bitmap, reserved byte, and six simultaneous key usages. */
typedef struct {
	BYTE mod;
//    struct {
//        unsigned LCtrl:1;
//        unsigned LShift:1;
//        unsigned LAlt:1;
//        unsigned LWin:1;
//        /**/
//        unsigned RCtrl:1;
//        unsigned RShift:1;
//        unsigned RAlt:1;
//        unsigned RWin:1;
//        } mod;
	BYTE reserved;
	BYTE keycode[6];
} BOOT_KBD_REPORT;

/* Function prototypes */
/* Probe/configure boot interfaces, then poll their interrupt-IN endpoints. */
BOOL HIDMProbe(BYTE address, DWORD flags);
BOOL HIDKProbe(BYTE address, DWORD flags);
void HID_init(void);
BYTE mousePoll(BOOT_MOUSE_REPORT* buf);
BYTE kbdPoll(BOOT_KBD_REPORT* buf, WORD* bytes_read);
BOOL HIDMEventHandler(BYTE addr, BYTE event, void *data, DWORD size);
BOOL HIDKEventHandler(BYTE addr, BYTE event, void *data, DWORD size);
#endif // _HID_h_
