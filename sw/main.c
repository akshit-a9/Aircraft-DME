#include "xparameters.h"
#include "xil_printf.h"
#include "xuartps_hw.h"
#include "xtime_l.h"
#include "sleep.h"
#include "dme_pulse_gen.h"
#include "dme_rx.h"
#include "dme_gs.h"
#include "intc.h"

/* Exact names are in xparameters.h - search it for "DME_" */
#define DME_BASE    XPAR_DME_AC_DME_AC_TX_DME_PULSE_GEN_0_S00_AXI_BASEADDR
#define AC_RX_BASE  XPAR_DME_AC_DME_AC_RX_S00_AXI_BASEADDR              /* aircraft receiver   */
#define GS_RX_BASE  XPAR_DME_GS_DME_GS_RX_S00_AXI_BASEADDR              /* ground-station decoder */
#define GS_BASE     XPAR_DME_GS_DME_GROUND_STATION_0_S00_AXI_BASEADDR
#define AC_IRQ_ID   XPAR_FABRIC_DME_AC_DME_AC_RX_IRQ_INTR                /* IRQ_F2P[0] = 61 */
#define UART_BASE   STDIN_BASEADDRESS

#define CAL_PAIRS    27u     /* replies averaged at range 0 for PAIR_DELAY_0 (~1 s at 27 pps) */
#define GATE_LO_CNM  (-100)  /* replies outside -1 .. 201 NM cannot be ours: ignore them */
#define GATE_HI_CNM  20100

static u32  pps = 27;        /* DME tracking rate: 25-30 pps */
static u32  pair_delay_0;    /* PAIR_DELAY at range 0: all fixed delays (400 + 50 us, thresholds) */
static char line[32];
static u32  line_len;
static int  reporting = 1;   /* s toggles the once-a-second report */

/* Measured delay -> distance in 0.01 NM, rounded. Signed: near 0 NM it can dip below zero. */
static s32 delay_to_cnm(u32 delay)
{
    s64 num = ((s64)delay - (s64)pair_delay_0) * 1000;

    return (s32)((num >= 0 ? num + GS_CYC_PER_10NM / 2 : num - GS_CYC_PER_10NM / 2)
                 / (s64)GS_CYC_PER_10NM);
}

/* 0.01 NM -> "12.34" in buf (16 chars), so it can be printed with a field width */
static const char *fmt_nm(char *buf, s32 cnm)
{
    u32   a = (cnm < 0) ? (u32)(-cnm) : (u32)cnm;
    char *p = buf + 15;

    *p   = '\0';
    *--p = (char)('0' + a % 10);
    *--p = (char)('0' + a / 10 % 10);
    *--p = '.';
    a /= 100;
    do *--p = (char)('0' + a % 10); while ((a /= 10) != 0);
    if (cnm < 0)
        *--p = '-';
    return p;
}

static void print_nm(s32 cnm)
{
    char buf[16];

    xil_printf("%s", fmt_nm(buf, cnm));
}

/* Wait until replies scheduled before a change have arrived, then forget them */
static void settle(void)
{
    usleep(1000000u / pps + 5000u);             /* one pair period + the longest round trip */
    dme_rx_flush();
}

/* Average PAIR_DELAY over CAL_PAIRS replies with the ground station at 0 NM,
   standing still and answering every interrogation */
static int calibrate(void)
{
    s32   saved_kt  = gs_speed_kt();
    u32   saved_eff = gs_efficiency(), n = 0, d;
    u32   saved;
    u64   sum = 0;
    XTime start, now;

    gs_set_speed_kt(0);
    saved = gs_range_cnm();
    gs_set_efficiency(100);
    gs_set_range_cnm(0);
    settle();
    XTime_GetTime(&start);
    do {
        if (dme_rx_pop(&d)) {
            sum += d;
            n++;
        }
        XTime_GetTime(&now);
    } while (n < CAL_PAIRS && now - start < 3u * COUNTS_PER_SECOND);

    gs_set_range_cnm(saved);
    gs_set_efficiency(saved_eff);
    gs_set_speed_kt(saved_kt);
    settle();
    if (n == 0) {
        xil_printf("calibration failed: no replies at 0 NM\r\n");
        return -1;
    }
    pair_delay_0 = (u32)((sum + n / 2) / n);
    xil_printf("calibrated: PAIR_DELAY_0 = %lu cycles (%lu pairs)\r\n",
               (unsigned long)pair_delay_0, (unsigned long)n);
    return 0;
}

static void print_help(void)
{
    xil_printf("commands: r <NM>  set range 0-200 (e.g. r 50, r 12.5)\r\n"
               "          v <kt>  set speed, + away / - towards (e.g. v 600, v -450, v 0)\r\n"
               "          e <%%>   set reply efficiency 0-100\r\n"
               "          p <pps> set pulse-pair rate 1-2222\r\n"
               "          c       recalibrate at 0 NM\r\n"
               "          s       pause / resume the report\r\n"
               "report, per second: GS rx = interrogations decoded, tx = replies (%% answered),\r\n"
               "  busy = ignored while replying, bad = pulses with no valid partner;\r\n"
               "  AC tx = interrogations sent, rx = replies decoded, missed = not read by the ISR,\r\n"
               "  gate = outside -1..201 NM\r\n");
}

/* "12.5" -> 1250. Returns -1 if there is no number. */
static int parse_cnm(const char *s, u32 *cnm)
{
    u32 whole = 0, frac = 0, digits = 0, fdigits = 0;

    while (*s == ' ') s++;
    for (; *s >= '0' && *s <= '9' && digits < 6; s++, digits++)
        whole = whole * 10 + (u32)(*s - '0');
    if (*s == '.')
        for (s++; *s >= '0' && *s <= '9' && fdigits < 2; s++, fdigits++)
            frac = frac * 10 + (u32)(*s - '0');
    if (digits == 0 && fdigits == 0)
        return -1;
    if (fdigits == 1)
        frac *= 10;
    *cnm = whole * 100 + frac;
    return 0;
}

/* "27" -> 27. Returns -1 if there is no number or it has a fraction. */
static int parse_uint(const char *s, u32 *v)
{
    u32 n = 0, digits = 0;

    while (*s == ' ') s++;
    for (; *s >= '0' && *s <= '9' && digits < 9; s++, digits++)
        n = n * 10 + (u32)(*s - '0');
    while (*s == ' ') s++;
    if (digits == 0 || *s != '\0')
        return -1;
    *v = n;
    return 0;
}

/* "-450" -> -450. Returns -1 if there is no number or it has a fraction. */
static int parse_int(const char *s, s32 *v)
{
    u32 n;
    int neg = 0;

    while (*s == ' ') s++;
    if (*s == '-' || *s == '+')
        neg = (*s++ == '-');
    if (parse_uint(s, &n) != 0 || n > 0x7FFFFFFFu)
        return -1;
    *v = neg ? -(s32)n : (s32)n;
    return 0;
}

static void run_command(const char *s)
{
    u32 v;
    s32 kt;

    while (*s == ' ') s++;
    switch (*s) {
    case 'r':
        if (parse_cnm(s + 1, &v) != 0 || gs_set_range_cnm(v) != 0) {
            xil_printf("range must be 0-200 NM\r\n");
            break;
        }
        settle();
        xil_printf("range set to ");
        print_nm((s32)v);
        xil_printf(" NM\r\n");
        break;
    case 'v':                                   /* replies in flight stay valid: no settle */
        if (parse_int(s + 1, &kt) != 0 || gs_set_speed_kt(kt) != 0) {
            xil_printf("speed must be -%d..%d kt\r\n", GS_MAX_SPEED_KT, GS_MAX_SPEED_KT);
            break;
        }
        xil_printf("speed set to %d kt (%s)\r\n", (int)kt,
                   kt > 0 ? "flying away" : kt < 0 ? "flying towards" : "standing still");
        break;
    case 'e':
        if (parse_uint(s + 1, &v) != 0 || gs_set_efficiency(v) != 0) {
            xil_printf("efficiency must be 0-100 %%\r\n");
            break;
        }
        xil_printf("reply efficiency set to %lu %%\r\n", (unsigned long)v);
        break;
    case 'p':
        if (parse_uint(s + 1, &v) != 0 || dme_set_rate(v) != 0) {
            xil_printf("rate must be 1-2222 pairs/s\r\n");
            break;
        }
        pps = v;
        settle();
        xil_printf("rate set to %lu pps, ILA: 1 sample = %lu cycles, window = %lu us\r\n",
                   (unsigned long)pps, (unsigned long)dme_ila_decimation(),
                   (unsigned long)(dme_ila_decimation() * DME_ILA_DEPTH / 100u));
        break;
    case 'c':
        calibrate();
        break;
    case 's':
        reporting = !reporting;
        xil_printf("report %s\r\n", reporting ? "resumed" : "paused, s to resume");
        break;
    default:
        print_help();
        break;
    }
}

/* Collect a command line without blocking: echo, handle backspace, run on Enter */
static void poll_uart(void)
{
    while (XUartPs_IsReceiveData(UART_BASE)) {
        char c = (char)XUartPs_RecvByte(UART_BASE);

        if (c == '\r' || c == '\n') {
            if (line_len > 0) {
                xil_printf("\r\n");
                line[line_len] = '\0';
                line_len = 0;
                run_command(line);
            }
        } else if ((c == '\b' || c == 0x7F) && line_len > 0) {
            line_len--;
            xil_printf("\b \b");
        } else if (c >= ' ' && line_len < sizeof(line) - 1) {
            line[line_len++] = c;
            XUartPs_SendByte(UART_BASE, (u8)c);
        }
    }
}

enum { AC_TX, GS_RX, GS_TX, AC_RX, GS_BUSY, GS_BAD, AC_BAD, AC_MISSED, N_COUNTS };

/* Once a second: distance from the replies queued by the ISR, plus the counters, as
   counts for the last second. While moving, the GS range is the model's position now and
   the AC one averages the last second, so it trails by about half a second (0.08 NM at
   600 kt). With print = 0 the queue and the counts still advance, so nothing piles up. */
static void report(int print)
{
    static u32 prev[N_COUNTS];
    u32 now[N_COUNTS] = {
        [AC_TX] = dme_pair_count(),                [GS_RX] = dme_rx_pair_count(GS_RX_BASE),
        [GS_TX] = gs_replies(),                    [AC_RX] = dme_rx_pair_count(AC_RX_BASE),
        [GS_BUSY] = gs_busy_drops(),               [GS_BAD] = dme_rx_reject_count(GS_RX_BASE),
        [AC_BAD] = dme_rx_reject_count(AC_RX_BASE), [AC_MISSED] = dme_rx_missed(),
    };
    u32 c[N_COUNTS], i, d, n = 0, outside = 0;
    s32 cnm, min = 0x7FFFFFFF, max = -0x7FFFFFFF;
    s64 sum = 0;
    char b0[16], b1[16], b2[16];

    for (i = 0; i < N_COUNTS; i++) {
        c[i] = now[i] - prev[i];
        prev[i] = now[i];
    }
    while (dme_rx_pop(&d)) {
        cnm = delay_to_cnm(d);
        if (cnm < GATE_LO_CNM || cnm > GATE_HI_CNM) {
            outside++;
            continue;
        }
        n++;
        sum += cnm;
        if (cnm < min) min = cnm;
        if (cnm > max) max = cnm;
    }

    if (!print)
        return;

    /* GS  range  199.90 NM   -700 kt | rx  27  tx   3  11% (set  10%)  busy 0  bad 0
       AC  meas   199.80 NM   3 pairs | tx  27  rx   3  bad 0  missed 0  gate 0  spread 199.75..199.85 */
    xil_printf("GS  range  %7s NM %6d kt | rx %3lu  tx %3lu %3lu%% (set %3lu%%)  busy %lu  bad %lu\r\n",
               fmt_nm(b0, (s32)gs_range_cnm()), (int)gs_speed_kt(),
               (unsigned long)c[GS_RX], (unsigned long)c[GS_TX],
               (unsigned long)(c[GS_RX] ? c[GS_TX] * 100u / c[GS_RX] : 0u),
               (unsigned long)gs_efficiency(), (unsigned long)c[GS_BUSY], (unsigned long)c[GS_BAD]);
    xil_printf("AC  meas   %7s NM %3lu pairs | tx %3lu  rx %3lu  bad %lu  missed %lu  gate %lu",
               n ? fmt_nm(b0, (s32)((sum + (sum >= 0 ? n / 2 : -(s64)(n / 2))) / (s64)n)) : "---",
               (unsigned long)n, (unsigned long)c[AC_TX], (unsigned long)c[AC_RX],
               (unsigned long)c[AC_BAD], (unsigned long)c[AC_MISSED], (unsigned long)outside);
    if (n > 0)
        xil_printf("  spread %s..%s", fmt_nm(b1, min), fmt_nm(b2, max));
    xil_printf("\r\n");
}

int main(void)
{
    XTime now, next;

    dme_init(DME_BASE);
    dme_set_rate(pps);

    if (intc_init() != 0)
        xil_printf("interrupt controller setup failed\r\n");
    dme_rx_init(AC_RX_BASE);
    dme_rx_init(GS_RX_BASE);
    gs_init(GS_BASE);
    intc_connect(AC_IRQ_ID, dme_rx_isr, (void *)AC_RX_BASE);

    dme_rx_enable(GS_RX_BASE, 1, 0);            /* ground station listening ...         */
    gs_enable(1);
    dme_rx_enable(AC_RX_BASE, 1, 1);            /* ... and the aircraft receiver, before */
    dme_enable(1);                              /* the first pair is sent                */
    xil_printf("\r\nDME running at %lu pps, ground station replying\r\n", (unsigned long)pps);

    calibrate();
    print_help();

    XTime_GetTime(&next);
    next += COUNTS_PER_SECOND;
    while (1) {
        poll_uart();
        XTime_GetTime(&now);
        if (now >= next) {
            next += COUNTS_PER_SECOND;
            report(reporting && line_len == 0); /* don't print over a half-typed command */
        }
    }
    return 0;
}
