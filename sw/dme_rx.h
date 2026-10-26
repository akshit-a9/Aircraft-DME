#ifndef DME_RX_H
#define DME_RX_H

#include "xil_types.h"

void dme_rx_init(UINTPTR base);
void dme_rx_enable(int on);
void dme_rx_isr(void *ref);
int  dme_rx_pop(u32 *delay);
u32  dme_rx_pair_count(void);
u32  dme_rx_last_spacing(void);
u32  dme_rx_reject_count(void);

#endif
