#ifndef DME_RX_H
#define DME_RX_H

#include "xil_types.h"

/* Every function takes the base address of one dme_pulse_pair_detector instance
   (aircraft receiver or ground-station decoder). Only one instance uses the
   interrupt and the delay queue. */
void dme_rx_init(UINTPTR base);
void dme_rx_enable(UINTPTR base, int on, int irq_on);
void dme_rx_isr(void *ref);                 /* ref = base address of the interrupting instance */
int  dme_rx_pop(u32 *delay);
void dme_rx_flush(void);
u32  dme_rx_missed(void);
u32  dme_rx_pair_count(UINTPTR base);
u32  dme_rx_last_spacing(UINTPTR base);
u32  dme_rx_reject_count(UINTPTR base);

#endif
