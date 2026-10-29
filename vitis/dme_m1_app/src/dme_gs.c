#include "xil_io.h"
#include "dme_gs.h"

#define REG_CTRL        0x00   /* bit 0 enable (reset 1), bit 1 clear counters  */
#define REG_FIXED_DELAY 0x04   /* reply delay after the decoded P2 (reset 5000) */
#define REG_RANGE_DELAY 0x08   /* 2R/c, cycles. Write: set. Read: current       */
#define REG_REPLIES     0x0C   /* replies started (read-only)                   */
#define REG_BUSY_DROPS  0x10   /* interrogations ignored while busy (read-only) */
#define REG_EFFICIENCY  0x14   /* percent answered (reset 100)                  */
#define REG_RANGE_RATE  0x1C   /* signed, 2^-32 cycles per cycle                */

static UINTPTR gs_base;
static s32     speed_kt;

void gs_init(UINTPTR base)
{
    gs_base = base;
    Xil_Out32(gs_base + REG_CTRL, 0);           /* off while setting up          */
    gs_set_speed_kt(0);
    gs_set_range_cnm(0);                        /* FIXED_DELAY keeps its 50 us reset value */
    gs_set_efficiency(100);
}

void gs_enable(int on)
{
    Xil_Out32(gs_base + REG_CTRL, on ? 1u : 0u);
}

/* The scheduler reads RANGE_DELAY when it decodes an interrogation, so a new
   range applies from the next interrogation on. */
int gs_set_range_cnm(u32 centi_nm)
{
    if (centi_nm > GS_MAX_RANGE_CNM)
        return -1;

    u32 cycles = (centi_nm * GS_CYC_PER_10NM + 500u) / 1000u;   /* 0.01 NM -> cycles, rounded */

    Xil_Out32(gs_base + REG_RANGE_DELAY, cycles);
    return 0;
}

u32 gs_range_cnm(void)
{
    u32 cycles = Xil_In32(gs_base + REG_RANGE_DELAY);

    return (cycles * 1000u + GS_CYC_PER_10NM / 2) / GS_CYC_PER_10NM;
}

/* knots -> RANGE_RATE: kt / 3600 s / 1e8 cycles x 1235.6 cycles/NM x 2^32 = 14.74 per knot */
int gs_set_speed_kt(s32 knots)
{
    if (knots > GS_MAX_SPEED_KT || knots < -GS_MAX_SPEED_KT)
        return -1;

    s64 num  = (s64)knots * GS_CYC_PER_10NM * 4294967296LL;
    s64 den  = 3600000000000LL;                 /* 10 x 3600 x 1e8 */
    s32 rate = (s32)((num >= 0 ? num + den / 2 : num - den / 2) / den);

    Xil_Out32(gs_base + REG_RANGE_RATE, (u32)rate);
    speed_kt = knots;
    return 0;
}

s32 gs_speed_kt(void)
{
    return speed_kt;
}

int gs_set_efficiency(u32 percent)
{
    if (percent > 100u)
        return -1;
    Xil_Out32(gs_base + REG_EFFICIENCY, percent);
    return 0;
}

u32 gs_efficiency(void)
{
    return Xil_In32(gs_base + REG_EFFICIENCY);
}

u32 gs_replies(void)
{
    return Xil_In32(gs_base + REG_REPLIES);
}

u32 gs_busy_drops(void)
{
    return Xil_In32(gs_base + REG_BUSY_DROPS);
}
