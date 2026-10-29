#include "xil_io.h"
#include "dme_rx.h"

#define REG_CTRL         0x00   /* bit 0 enable, bit 2 irq enable                */
#define REG_STATUS       0x04   /* bit 0 pair ready: write 1 to clear (irq low)  */
#define REG_PAIR_COUNT   0x20   /* valid pairs (read-only)                       */
#define REG_PAIR_DELAY   0x24   /* tx pair start -> received P1, cycles (read-only) */
#define REG_LAST_SPACING 0x28   /* P1 -> P2 of the last valid pair (read-only)   */
#define REG_REJECT_COUNT 0x2C   /* P1s with no valid P2 (read-only)              */

#define CTRL_ENABLE  0x1u
#define CTRL_IRQ_EN  0x4u

#define QUEUE_LEN    32u        /* delays kept between main-loop reads (~1 s at 27 pps) */

static volatile u32 queue[QUEUE_LEN];
static volatile u32 head, tail;   /* free-running; ISR writes head, main reads tail */
static volatile u32 last_count;   /* PAIR_COUNT seen by the previous interrupt       */
static volatile u32 missed;       /* valid pairs whose delay was never read          */

void dme_rx_init(UINTPTR base)
{
    Xil_Out32(base + REG_CTRL, 0);              /* start with the receiver off */
    Xil_Out32(base + REG_STATUS, 1);            /* drop any stale pair ready   */
}

/* irq_on: this instance interrupts the CPU and feeds the delay queue */
void dme_rx_enable(UINTPTR base, int on, int irq_on)
{
    if (on && irq_on) {
        head = tail = 0;
        missed = 0;
        last_count = Xil_In32(base + REG_PAIR_COUNT);
    }
    Xil_Out32(base + REG_CTRL, on ? (CTRL_ENABLE | (irq_on ? CTRL_IRQ_EN : 0u)) : 0u);
}

/* One interrupt per valid pair: read the delay, acknowledge, queue it.
   STATUS must be cleared or the level-high irq re-enters forever.
   A PAIR_COUNT jump of more than 1 means a pair arrived before the last one
   was acknowledged, so its delay was overwritten. */
void dme_rx_isr(void *ref)
{
    UINTPTR base  = (UINTPTR)ref;
    u32     delay = Xil_In32(base + REG_PAIR_DELAY);
    u32     count = Xil_In32(base + REG_PAIR_COUNT);

    Xil_Out32(base + REG_STATUS, 1);
    if (count - last_count > 1)
        missed += count - last_count - 1;
    last_count = count;

    queue[head % QUEUE_LEN] = delay;
    head++;
}

/* Oldest queued delay -> *delay. Returns 0 when the queue is empty.
   If the main loop fell behind, skip the entries that were overwritten. */
int dme_rx_pop(u32 *delay)
{
    if (head - tail > QUEUE_LEN)
        tail = head - QUEUE_LEN;
    if (tail == head)
        return 0;

    *delay = queue[tail % QUEUE_LEN];
    tail++;
    return 1;
}

/* Drop everything queued so far (e.g. after changing the range) */
void dme_rx_flush(void)
{
    tail = head;
}

u32 dme_rx_missed(void)
{
    return missed;
}

u32 dme_rx_pair_count(UINTPTR base)
{
    return Xil_In32(base + REG_PAIR_COUNT);
}

u32 dme_rx_last_spacing(UINTPTR base)
{
    return Xil_In32(base + REG_LAST_SPACING);
}

u32 dme_rx_reject_count(UINTPTR base)
{
    return Xil_In32(base + REG_REJECT_COUNT);
}
