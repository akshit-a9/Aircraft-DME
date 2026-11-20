/* dme.h - registers of dme_aircraft (rtl/dme_aircraft.v): the aircraft DME and the control
   lines of the professor's ground-station IP. One AXI-Lite block at a fixed address. */
#ifndef DME_H
#define DME_H

#include "xil_types.h"
#include "xil_io.h"

#define DME_BASE        0x43C00000u      /* fixed in scripts/build.tcl */
#define DME_IRQ_ID      61u              /* IRQ_F2P[0] */
#define DME_CLK_HZ      100000000u

/* register offsets */
#define DME_CTRL        0x00u   /* bit0 TX_EN, bit1 RX_EN, bit2 IRQ_EN, bit3 RX_SRC (1 = o_gs_pulse) */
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
#define DME_GS_DISTANCE 0x40u   /* metres */
#define DME_GS_SPEED    0x44u   /* m/s */
#define DME_GS_FLAGS    0x48u   /* bit0 fly, bit1 away, bit2 squitter */
#define DME_GS_EFF      0x4Cu   /* % */
#define DME_GS_SQ_RATE  0x50u   /* squitter pairs/s */
#define DME_GS_DIST_NOW 0x54u   /* the GS's distance right now, metres */
#define DME_GS_ERRORS   0x58u   /* [15:0] width errors, [31:16] spacing errors */
#define DME_ID          0x5Cu   /* 0x444D4502 */
#define DME_TS(i)       (0x80u + 4u * (i))
#define DME_TS_MAX      32u

#define DME_CTRL_TX     0x1u
#define DME_CTRL_RX     0x2u
#define DME_CTRL_IRQ    0x4u
#define DME_CTRL_SRC    0x8u

#define GS_FLY          0x1u
#define GS_AWAY         0x2u
#define GS_SQUITTER     0x4u

/* The GS delays each way by floor(metres * 334 * 33 / 32768) cycles, so one metre of
   distance is 2 * 11022 / 32768 = 0.6727 cycles of round trip (0.8 % more than c). */
#define GS_NUM          11022u
#define GS_DEN          32768u
#define GS_MAX_M        389000u          /* above 389,672 m the GS's 32-bit maths wraps */

static inline u32  dme_rd(u32 off)        { return Xil_In32(DME_BASE + off); }
static inline void dme_wr(u32 off, u32 v) { Xil_Out32(DME_BASE + off, v); }

#endif
