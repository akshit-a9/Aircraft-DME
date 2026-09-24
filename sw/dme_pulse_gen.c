#include "xil_io.h"
#include "dme_pulse_gen.h"

#define REG_CTRL    0x00   /* bit 0 = enable               */
#define REG_PERIOD  0x04   /* clock cycles per pulse pair  */
#define REG_COUNT   0x08   /* pulse pairs sent (read-only) */
#define REG_DECIM   0x0C   /* ILA: one sample every N cycles */

static UINTPTR dme_base;

/* Smallest power of 2 so that DME_ILA_DEPTH samples cover one period
   plus a second full pair: two complete pairs after the trigger */
static u32 ila_decimation(u32 period)
{
    u32 need = period + DME_MIN_PERIOD_CYC;
    u32 n    = (need + DME_ILA_DEPTH - 1) / DME_ILA_DEPTH;
    u32 p    = 1;

    while (p < n)
        p <<= 1;
    return p;
}

void dme_init(UINTPTR base)
{
    dme_base = base;
    Xil_Out32(dme_base + REG_CTRL, 0);          /* start with the generator off */
}

int dme_set_rate(u32 pairs_per_sec)
{
    if (pairs_per_sec == 0)
        return -1;

    u32 period = DME_PL_CLK_HZ / pairs_per_sec; /* pairs/s -> cycles per pair */

    if (period < DME_MIN_PERIOD_CYC)            /* pulse 2 would not fit      */
        return -1;

    Xil_Out32(dme_base + REG_PERIOD, period);
    Xil_Out32(dme_base + REG_DECIM, ila_decimation(period));
    return 0;
}

void dme_enable(int on)
{
    Xil_Out32(dme_base + REG_CTRL, on ? 1u : 0u);
}

u32 dme_pair_count(void)
{
    return Xil_In32(dme_base + REG_COUNT);
}

u32 dme_ila_decimation(void)
{
    return Xil_In32(dme_base + REG_DECIM);
}