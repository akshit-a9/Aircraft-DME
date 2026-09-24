#include <stdio.h>
#include "xparameters.h"
#include "xil_printf.h"
#include "sleep.h"
#include "dme_pulse_gen.h"

/* Exact name is in xparameters.h - search it for "DME_PULSE_GEN" */
#define DME_BASE  XPAR_DME_PULSE_GEN_0_S00_AXI_BASEADDR

int main(void)
{
    unsigned long pps = 27;                     /* DME tracking rate: 25-30 pps */

    dme_init(DME_BASE);
    dme_set_rate(pps);
    dme_enable(1);
    xil_printf("DME pulse-pair generator running at %lu pps\r\n", pps);

    while (1) {
        xil_printf("\r\nNew rate in pairs/s (1-2222): ");   /* one pair = 450 us */
        if (scanf("%lu", &pps) != 1) {
            getchar();                          /* drop the bad character */
            continue;
        }

        if (dme_set_rate(pps) != 0) {
            xil_printf("%lu is out of range\r\n", pps);
            continue;
        }

        /* Check the hardware: count pulse pairs for one second */
        u32 before = dme_pair_count();
        sleep(1);
        u32 after  = dme_pair_count();
        xil_printf("set %lu pps -> measured %lu pairs in 1 s\r\n",
                   pps, (unsigned long)(after - before));
        
        u32 n = dme_ila_decimation();
        xil_printf("ILA: 1 sample = %lu cycles, window = %lu us\r\n",
                   (unsigned long)n, (unsigned long)(n * DME_ILA_DEPTH / 100u));
    }
    return 0;
}