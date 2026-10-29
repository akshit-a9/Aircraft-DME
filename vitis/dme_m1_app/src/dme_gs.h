#ifndef DME_GS_H
#define DME_GS_H

#include "xil_types.h"

#define GS_CYC_PER_10NM   12356u     /* round trip for 10 NM: 2 x 18520 m / c x 100 MHz */
#define GS_MAX_RANGE_CNM  20000u     /* 200.00 NM, the top of the distance model        */
#define GS_MAX_SPEED_KT   3000       /* |speed| limit for gs_set_speed_kt               */

void gs_init(UINTPTR base);
void gs_enable(int on);
int  gs_set_range_cnm(u32 centi_nm);    /* range in 0.01 NM units, 0 .. GS_MAX_RANGE_CNM */
u32  gs_range_cnm(void);                /* current range: moves while the speed is not 0 */
int  gs_set_speed_kt(s32 knots);        /* + flying away, - towards; stops at 0 and 200 NM */
s32  gs_speed_kt(void);
int  gs_set_efficiency(u32 percent);    /* share of interrogations answered, 0 .. 100 */
u32  gs_efficiency(void);
u32  gs_replies(void);
u32  gs_busy_drops(void);

#endif
