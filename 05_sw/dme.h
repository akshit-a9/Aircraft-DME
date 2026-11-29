/* dme.h - registers of dme_aircraft (01_rtl/dme_aircraft.v), the aircraft DME. One AXI-Lite block
   at a fixed address. The ground station is set from a VIO; the aircraft cannot see it. */
#ifndef DME_H
#define DME_H

#include "xil_types.h"
#include "xil_io.h"

#define DME_BASE        0x43C00000u      /* fixed in 06_scripts/build.tcl */
#define DME_IRQ_ID      61u              /* IRQ_F2P[0] */
#define DME_CLK_HZ      100000000u

/* register offsets */
#define DME_CTRL        0x00u   /* bit0 TX_EN, bit1 RX_EN, bit2 IRQ_EN */
#define DME_STATUS      0x04u   /* bit0 DONE, write 1 to clear */
#define DME_PERIOD      0x08u   /* cycles between interrogations, before jitter */
#define DME_JITTER      0x0Cu   /* random extra cycles = lfsr & JITTER */
#define DME_WIDTH       0x10u   /* pulse width, cycles */
#define DME_SPACING     0x14u   /* P1 start -> P2 start, cycles */
#define DME_STEP        0x18u   /* (1024 << 16) / WIDTH */
#define DME_WINDOW      0x1Cu   /* listening window, cycles */
#define DME_TH_HI       0x20u
#define DME_TH_LO       0x24u
#define DME_EXPECTED    0x28u   /* reply P1 -> P2, cycles */
#define DME_TOL         0x2Cu
#define DME_COUNT       0x30u   /* valid pairs in the last window */
#define DME_TX_COUNT    0x34u
#define DME_RX_PAIRS    0x38u
#define DME_ILA_DECIM   0x3Cu
#define DME_ID          0x5Cu   /* 0x444D4503 */
#define DME_ID_VALUE    0x444D4503u
#define DME_TS(i)       (0x80u + 4u * (i))
#define DME_TS_MAX      32u

#define DME_CTRL_TX     0x1u
#define DME_CTRL_RX     0x2u
#define DME_CTRL_IRQ    0x4u

/* The signal's travel time in this setup: the GS delays each way by
   floor(metres * 334 * 33 / 32768) cycles, so one metre of distance is
   2 * 11022 / 32768 = 0.6727 cycles of round trip (0.8 % more than c). */
#define GS_NUM          11022u
#define GS_DEN          32768u

static inline u32  dme_rd(u32 off)        { return Xil_In32(DME_BASE + off); }
static inline void dme_wr(u32 off, u32 v) { Xil_Out32(DME_BASE + off, v); }

#endif
