#include <stdio.h>
#include "xparameters.h"
#include "xil_printf.h"
#include "sleep.h"
#include "dme_pulse_gen.h"
#include "dme_rx.h"
#include "intc.h"

/* Exact names are in xparameters.h - search it for "DME_PULSE" */
#define DME_BASE   XPAR_DME_PULSE_GEN_0_S00_AXI_BASEADDR
#define RX_BASE    XPAR_DME_PULSE_PAIR_DETEC_0_S00_AXI_BASEADDR
#define RX_IRQ_ID  XPAR_FABRIC_DME_PULSE_PAIR_DETEC_0_IRQ_INTR   /* IRQ_F2P[0] = 61 */

/* Receiver check: pairs found in the last second, and the spread of the
   delays the ISR queued (constant delay = t_cal, 1 cycle = 10 ns) */
static void print_rx_summary(u32 rx_pairs)
{
    u32 d, n = 0, min = 0xFFFFFFFFu, max = 0;

    while (dme_rx_pop(&d)) {
        n++;
        if (d < min) min = d;
        if (d > max) max = d;
    }

    xil_printf("rx: %lu valid pairs in 1 s, spacing %lu cycles, rejects %lu\r\n",
               (unsigned long)rx_pairs, (unsigned long)dme_rx_last_spacing(),
               (unsigned long)dme_rx_reject_count());
    if (n > 0)
        xil_printf("rx: delay %lu..%lu cycles over the last %lu pairs\r\n",
                   (unsigned long)min, (unsigned long)max, (unsigned long)n);
}

int main(void)
{
    unsigned long pps = 27;                     /* DME tracking rate: 25-30 pps */

    dme_init(DME_BASE);
    dme_set_rate(pps);
    dme_enable(1);
    xil_printf("DME pulse-pair generator running at %lu pps\r\n", pps);

    if (intc_init() != 0)
        xil_printf("interrupt controller setup failed\r\n");
    dme_rx_init(RX_BASE);
    intc_connect(RX_IRQ_ID, dme_rx_isr, NULL);
    dme_rx_enable(1);
    xil_printf("DME receiver running, one interrupt per valid pair\r\n");

    while (1) {
        xil_printf("\r\nNew rate in pairs/s (1-2222): "); // One pair takes 450us; so max throughput of the generator.
        if (scanf("%lu", &pps) != 1) {
            getchar();                          /* drop the bad character */
            continue;
        }

        if (dme_set_rate(pps) != 0) {
            xil_printf("%lu is out of range\r\n", pps);
            continue;
        }

        /* Check the hardware: count pulse pairs sent and received for one second */
        u32 tx_before = dme_pair_count(), rx_before = dme_rx_pair_count();
        sleep(1);
        u32 tx_after  = dme_pair_count(), rx_after  = dme_rx_pair_count();
        xil_printf("set %lu pps -> measured %lu pairs in 1 s\r\n",
                   pps, (unsigned long)(tx_after - tx_before));
        print_rx_summary(rx_after - rx_before);

        u32 n = dme_ila_decimation();
        xil_printf("ILA: 1 sample = %lu cycles, window = %lu us\r\n",
                   (unsigned long)n, (unsigned long)(n * DME_ILA_DEPTH / 100u));
    }
    return 0;
}
