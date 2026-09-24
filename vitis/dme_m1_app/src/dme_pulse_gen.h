#ifndef DME_PULSE_GEN_H
#define DME_PULSE_GEN_H

#include "xil_types.h"

#define DME_PL_CLK_HZ       100000000u   /* FCLK_CLK0 = 100 MHz            */
#define DME_WIDTH_CYC       5000u        /* 50 us pulse                    */
#define DME_GAP_CYC         35000u       /* 350 us end of pulse 1 -> start of pulse 2 */
#define DME_MIN_PERIOD_CYC  (2u * DME_WIDTH_CYC + DME_GAP_CYC)   /* 45000 = 450 us */
#define DME_ILA_DEPTH       65536u       /* must match ila_0 Sample Data Depth */

void dme_init(UINTPTR base);
int  dme_set_rate(u32 pairs_per_sec);
void dme_enable(int on);
u32  dme_pair_count(void);
u32  dme_ila_decimation(void);

#endif