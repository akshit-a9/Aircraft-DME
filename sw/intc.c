#include "xparameters.h"
#include "xscugic.h"
#include "intc.h"

static XScuGic gic;             /* the Zynq interrupt controller */

/* Set up the GIC and route CPU interrupts to its dispatcher */
int intc_init(void)
{
    XScuGic_Config *cfg = XScuGic_LookupConfig(XPAR_SCUGIC_SINGLE_DEVICE_ID);

    if (cfg == NULL || XScuGic_CfgInitialize(&gic, cfg, cfg->CpuBaseAddress) != XST_SUCCESS)
        return -1;

    Xil_ExceptionInit();
    Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_INT,
                                 (Xil_ExceptionHandler)XScuGic_InterruptHandler, &gic);
    Xil_ExceptionEnable();
    return 0;
}

/* Attach a handler to a PL interrupt (level high, as packaged in the IP) */
int intc_connect(u32 irq_id, Xil_InterruptHandler handler, void *ref)
{
    XScuGic_SetPriorityTriggerType(&gic, irq_id, 0xA0, 0x1);   /* priority 0xA0, level high */

    if (XScuGic_Connect(&gic, irq_id, handler, ref) != XST_SUCCESS)
        return -1;

    XScuGic_Enable(&gic, irq_id);
    return 0;
}
