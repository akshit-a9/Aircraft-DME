#ifndef INTC_H
#define INTC_H

#include "xil_types.h"
#include "xil_exception.h"

int intc_init(void);
int intc_connect(u32 irq_id, Xil_InterruptHandler handler, void *ref);

#endif
