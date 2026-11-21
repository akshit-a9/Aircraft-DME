/* main.c - aircraft DME against the professor's ground station (GS).
 *
 * Hardware (rtl/dme_aircraft.v) sends a pulse pair every 1/rate s plus a random jitter, listens
 * for WINDOW cycles, stores the time of every valid pulse pair it hears, and interrupts at the
 * end of the window. This program:
 *   1. calibrates the fixed delay (50 us + pipelines) with the GS at 0 m,
 *   2. SEARCH: finds the delay that repeats over the last 15 windows (squitters land at random
 *      delays because of the jitter, our reply always at the same one),
 *   3. TRACK: takes the reply closest to the last known delay, within +-1.2 km,
 *      and goes back to SEARCH after 15 windows in a row without one,
 *   4. prints what the GS is set to and what the aircraft measures, once a second.
 *
 * Commands (UART 115200): d <m>, v <m/s>, t (towards), a (away), f (fly on/off), e <%>,
 * q <pps> (squitter, 0 = off), w <cycles> (pulse width), c (calibrate), r (restart search),
 * s (pause report), x (debug: receiver input), h (help).
 */
#include "xparameters.h"
#include "xil_printf.h"
#include "xuartps_hw.h"
#include "xtime_l.h"
#include "sleep.h"
#include "dme.h"
#include "intc.h"

#define UART_BASE     STDIN_BASEADDRESS

#define SEARCH_PPS    100u       /* interrogation rate while searching */
#define TRACK_PPS     30u        /* ... and while tracking */
#define JITTER_MASK   0x1FFFFu   /* up to 1.31 ms of random extra delay per interrogation */
#define WINDOW_CYC    380000u    /* 3.8 ms: covers the GS's whole range (2.67 ms) */

#define NWIN          15u        /* SEARCH looks at the last 15 windows */
#define LOCK_HITS     7u         /* ... and locks when one delay appears in 7 of them */
#define BIN_CYC       128u       /* histogram bin, 1.28 us */
#define NBINS         (WINDOW_CYC / BIN_CYC + 2u)
#define GATE_CYC      807        /* TRACK accepts +-1.2 km around the last delay (GS steps 1 km) */
#define LOST_WINDOWS  15u        /* TRACK gives up after 15 windows without a reply */
#define NREF          5u         /* TRACK centres the gate on the median of the last 5 replies */
#define STEP_M        500        /* a move of > 500 m between levels is one GS step (1 km) */

/* ---------------- windows from the interrupt ---------------- */
typedef struct {
    u32   n;                     /* pairs heard (only the first 32 are stored) */
    u32   ts[DME_TS_MAX];        /* cycles from our P1 to each pair's P1 */
} window_t;

#define RING 32u
static volatile window_t ring[RING];
static volatile u32 ring_head, ring_lost;
static u32 ring_tail;

static void dme_isr(void *ref)
{
    volatile window_t *w = &ring[ring_head % RING];
    u32 i, n = dme_rd(DME_COUNT);

    (void)ref;
    w->n = n;
    if (n > DME_TS_MAX) n = DME_TS_MAX;
    for (i = 0; i < n; i++)
        w->ts[i] = dme_rd(DME_TS(i));
    dme_wr(DME_STATUS, 1u);                     /* clear DONE: irq drops */
    if (ring_head - ring_tail >= RING) ring_lost++;
    ring_head++;
}

static int pop_window(window_t *w)
{
    u32 i;

    if (ring_head - ring_tail > RING)           /* main loop fell behind: skip the old ones */
        ring_tail = ring_head - RING;
    if (ring_tail == ring_head)
        return 0;
    w->n = ring[ring_tail % RING].n;
    for (i = 0; i < w->n && i < DME_TS_MAX; i++)
        w->ts[i] = ring[ring_tail % RING].ts[i];
    ring_tail++;
    return 1;
}

static void flush_windows(void) { ring_tail = ring_head; }

/* ---------------- settings ---------------- */
static u32 cal_d0;               /* delay at 0 m, cycles */
static u32 pps = SEARCH_PPS;
static int reporting = 1;

static void set_rate(u32 rate)
{
    pps = rate;
    dme_wr(DME_PERIOD, DME_CLK_HZ / rate);
}

static void set_width(u32 cyc)
{
    dme_wr(DME_WIDTH, cyc);
    dme_wr(DME_STEP, (1024u << 16) / cyc);
}

/* round-trip cycles beyond the 0 m delay -> metres, with the GS's own scale.
   +1: each way is floored, half a cycle on average. */
static s32 cyc_to_m(s32 r)
{
    s64 num = ((s64)r + 1) * GS_DEN;
    s64 den = 2 * GS_NUM;

    return (s32)((num >= 0 ? num + den / 2 : num - den / 2) / den);
}

/* ---------------- tracker ---------------- */
enum { SEARCH, TRACK };
static int state = SEARCH;

static u8  hist[NBINS];
static u16 hist_bins[NWIN][DME_TS_MAX];
static u8  hist_n[NWIN];
static u32 hist_pos, hist_fill;

static s32 ref[NREF];
static u32 ref_pos, misses;

/* per-second figures: replies, windows, pairs, and the lowest / highest distance accepted */
static u32 sec_windows, sec_replies, sec_pairs;
static s32 sec_min, sec_max;

/* speed from the GS's 1 km steps: time of each step, sign of the last one */
static XTime step_t[4];
static u32   n_steps;
static int   step_dir;            /* -1 towards, +1 away */
static s32   level_m;             /* distance level we are on */

static void start_search(void)
{
    u32 i;

    state = SEARCH;
    for (i = 0; i < NBINS; i++) hist[i] = 0;
    hist_pos = hist_fill = 0;
    n_steps = 0;
    step_dir = 0;
    set_rate(SEARCH_PPS);
}

/* SEARCH: add this window to the histogram of the last NWIN windows, lock when a delay
   (two neighbouring bins) appears in LOCK_HITS of them. Returns the locked delay or -1. */
static s32 search_step(const window_t *w)
{
    u32 i, b, best = 0, best_b = 0, n = (w->n < DME_TS_MAX) ? w->n : DME_TS_MAX;

    if (hist_fill == NWIN) {                     /* forget the oldest window */
        for (i = 0; i < hist_n[hist_pos]; i++)
            hist[hist_bins[hist_pos][i]]--;
    } else
        hist_fill++;
    hist_n[hist_pos] = 0;
    for (i = 0; i < n; i++) {
        s32 r = (s32)w->ts[i] - (s32)cal_d0;
        if (r < 0) r = 0;
        b = (u32)r / BIN_CYC;
        if (b >= NBINS - 1) continue;
        hist[b]++;
        hist_bins[hist_pos][hist_n[hist_pos]++] = (u16)b;
    }
    hist_pos = (hist_pos + 1) % NWIN;

    for (b = 0; b + 1 < NBINS; b++)
        if ((u32)hist[b] + hist[b + 1] > best) {
            best = (u32)hist[b] + hist[b + 1];
            best_b = b;
        }
    if (best < LOCK_HITS)
        return -1;

    /* lock on this window's own reply in the winning bins (if it has none, wait a window) */
    for (i = 0; i < n; i++) {
        s32 r = (s32)w->ts[i] - (s32)cal_d0;
        if (r >= (s32)(best_b * BIN_CYC) && r < (s32)((best_b + 2) * BIN_CYC))
            return r;
    }
    return -1;
}

static s32 median_ref(void)
{
    s32 a[NREF], t;
    u32 i, j;

    for (i = 0; i < NREF; i++) a[i] = ref[i];
    for (i = 1; i < NREF; i++)
        for (j = i; j > 0 && a[j - 1] > a[j]; j--) { t = a[j]; a[j] = a[j - 1]; a[j - 1] = t; }
    return a[NREF / 2];
}

/* No step for longer than this after the last one: the GS has stopped (fly off).
   Needs n_steps >= 2. */
static u64 stop_gap(void)
{
    u64 g = step_t[n_steps - 1] - step_t[n_steps - 2];
    return g + g / 2 + COUNTS_PER_SECOND;
}

/* The GS's step timer runs on through speed and direction changes, so the time between two
   steps is always one full step period, also across a direction change. Only a pause
   (fly off) stops the timer. */
static void note_level(s32 m)
{
    XTime now;
    u32 i;

    if (m - level_m > STEP_M || level_m - m > STEP_M) {
        int dir = (m > level_m) ? 1 : -1;

        XTime_GetTime(&now);
        if (n_steps >= 2) {
            u64 old_gap = step_t[n_steps - 1] - step_t[n_steps - 2];
            u64 new_gap = now - step_t[n_steps - 1];
            if (new_gap > stop_gap())
                n_steps = 0;                     /* GS had stopped: start over */
            else if (new_gap * 100 > old_gap * 112 || new_gap * 112 < old_gap * 100) {
                step_t[0] = step_t[n_steps - 1]; /* speed changed: keep only the last step */
                n_steps = 1;
            }
        }
        step_dir = dir;
        if (n_steps == 4) {
            for (i = 0; i < 3; i++) step_t[i] = step_t[i + 1];
            n_steps = 3;
        }
        step_t[n_steps++] = now;
        level_m = m;
    }
}

static void lock(s32 r)
{
    u32 i;

    for (i = 0; i < NREF; i++) ref[i] = r;
    ref_pos = 0;
    misses = 0;
    level_m = cyc_to_m(r);
    n_steps = 0;
    step_dir = 0;
    state = TRACK;
    set_rate(TRACK_PPS);
}

static void process(const window_t *w)
{
    u32 i, n = (w->n < DME_TS_MAX) ? w->n : DME_TS_MAX;

    sec_windows++;
    sec_pairs += w->n;

    if (state == SEARCH) {
        s32 r = search_step(w);
        if (r >= 0) lock(r);
        return;
    }

    /* TRACK: closest reply to the median of the last NREF */
    {
        s32 c = median_ref(), best = 0, best_d = GATE_CYC + 1, d, m;
        for (i = 0; i < n; i++) {
            s32 r = (s32)w->ts[i] - (s32)cal_d0;
            d = r > c ? r - c : c - r;
            if (d < best_d) { best_d = d; best = r; }
        }
        if (best_d > GATE_CYC) {
            if (++misses >= LOST_WINDOWS) start_search();
            return;
        }
        misses = 0;
        ref[ref_pos] = best;
        ref_pos = (ref_pos + 1) % NREF;
        m = cyc_to_m(best);
        sec_replies++;
        if (sec_replies == 1 || m < sec_min) sec_min = m;
        if (sec_replies == 1 || m > sec_max) sec_max = m;
        note_level(cyc_to_m(median_ref()));
    }
}

/* speed in m/s from the step times: 1000 m per step. 0 if the GS has stopped stepping. */
static s32 speed_ms(void)
{
    XTime now;
    u64 span;

    if (n_steps < 2)
        return 0;
    XTime_GetTime(&now);
    span = step_t[n_steps - 1] - step_t[0];
    if (now - step_t[n_steps - 1] > stop_gap())
        return 0;                                /* stopped stepping */
    return (s32)((u64)(n_steps - 1) * 1000u * COUNTS_PER_SECOND / span) * step_dir;
}

/* ---------------- calibration ---------------- */
static int calibrate(void)
{
    u32 save_d = dme_rd(DME_GS_DISTANCE), save_f = dme_rd(DME_GS_FLAGS);
    u32 save_e = dme_rd(DME_GS_EFF), n = 0;
    u64 sum = 0;
    window_t w;
    XTime start, now;

    dme_wr(DME_GS_FLAGS, 0);
    dme_wr(DME_GS_EFF, 100);
    dme_wr(DME_GS_DISTANCE, 0);
    set_rate(SEARCH_PPS);
    usleep(100000);
    flush_windows();
    XTime_GetTime(&start);
    do {                                         /* 50 replies, at most 3 s */
        if (pop_window(&w) && w.n == 1) { sum += w.ts[0]; n++; }
        XTime_GetTime(&now);
    } while (n < 50 && now - start < 3u * COUNTS_PER_SECOND);
    dme_wr(DME_GS_DISTANCE, save_d);
    dme_wr(DME_GS_EFF, save_e);
    dme_wr(DME_GS_FLAGS, save_f);
    if (n < 10) {
        xil_printf("calibration FAILED: %lu replies at 0 m (check the GS errors)\r\n", (unsigned long)n);
        return -1;
    }
    cal_d0 = (u32)((sum + n / 2) / n);
    xil_printf("calibrated: delay at 0 m = %lu cycles (%lu.%02lu us), %lu replies\r\n",
               (unsigned long)cal_d0, (unsigned long)(cal_d0 / 100), (unsigned long)(cal_d0 % 100),
               (unsigned long)n);
    usleep(50000);
    flush_windows();
    start_search();
    return 0;
}

/* ---------------- printing ---------------- */
/* metres -> "123.456 km" */
static void print_km(s32 m)
{
    u32 a = (u32)(m < 0 ? -m : m);

    xil_printf("%s%lu.%03lu km", m < 0 ? "-" : "", (unsigned long)(a / 1000), (unsigned long)(a % 1000));
}

static void report(void)
{
    u32 flags = dme_rd(DME_GS_FLAGS), v = dme_rd(DME_GS_SPEED), errs = dme_rd(DME_GS_ERRORS);
    s32 sp;

    xil_printf("GS  set ");
    print_km((s32)dme_rd(DME_GS_DISTANCE));
    xil_printf("  now ");
    print_km((s32)dme_rd(DME_GS_DIST_NOW));
    if (flags & GS_FLY)
        xil_printf("  fly %s %lu m/s", (flags & GS_AWAY) ? "away" : "towards", (unsigned long)v);
    else
        xil_printf("  static");
    xil_printf("  eff %lu%%", (unsigned long)dme_rd(DME_GS_EFF));
    if (flags & GS_SQUITTER)
        xil_printf("  squitter %lu pps", (unsigned long)dme_rd(DME_GS_SQ_RATE));
    xil_printf("  err w%lu d%lu\r\n", (unsigned long)(errs & 0xFFFF), (unsigned long)(errs >> 16));

    xil_printf("AC  %s ", state == TRACK ? "TRACK " : "SEARCH");
    if (state == TRACK && sec_replies) {
        /* distance now = median of the last 5 replies (~0.2 s): follows a GS step at once,
           and one squitter that slipped into the gate does not move it */
        print_km(cyc_to_m(median_ref()));
        sp = speed_ms();
        if (sp == 0) xil_printf("  speed --- ");
        else         xil_printf("  speed %ld m/s %s", (long)(sp < 0 ? -sp : sp), sp < 0 ? "towards" : "away");
        xil_printf("  spread %ld..%ld m", (long)sec_min, (long)sec_max);
    } else if (state == TRACK)
        xil_printf("no reply this second");
    else
        xil_printf("looking for our reply");
    xil_printf("  | replies %lu/%lu  pairs/window %lu.%lu\r\n",
               (unsigned long)sec_replies, (unsigned long)sec_windows,
               (unsigned long)(sec_windows ? sec_pairs / sec_windows : 0),
               (unsigned long)(sec_windows ? (sec_pairs * 10 / sec_windows) % 10 : 0));
}

/* ---------------- commands ---------------- */
static char line[32];
static u32  line_len;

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

static void help(void)
{
    xil_printf("commands: d <m>     GS distance, 0-%lu m (e.g. d 100000)\r\n"
               "          v <m/s>   GS speed, 24-200 (e.g. v 200)\r\n"
               "          t / a     fly towards / away from the GS\r\n"
               "          f         fly on / off\r\n"
               "          e <%%>     reply efficiency 0-100\r\n"
               "          q <pps>   squitter rate 1-4095, q 0 = off\r\n"
               "          w <cyc>   pulse width in cycles (700 = 7 us)\r\n"
               "          i <n>     ILA: capture every n-th cycle (1 = pulse shape, 4 = 655 us, 20 = 3.3 ms)\r\n"
               "          c         calibrate at 0 m      r  restart search\r\n"
               "          s         pause / resume report h  this help\r\n"
               "          x         debug: receiver input o_gs_out <-> o_gs_pulse\r\n",
               (unsigned long)GS_MAX_M);
}

static void run_command(const char *s)
{
    u32 v, f = dme_rd(DME_GS_FLAGS);

    while (*s == ' ') s++;
    switch (*s) {
    case 'd':
        if (parse_uint(s + 1, &v) != 0 || v > GS_MAX_M) { xil_printf("distance must be 0-%lu m\r\n", (unsigned long)GS_MAX_M); break; }
        /* The GS loads i_distance only when the value changes. Nudge it by 1 m first, so that
           setting the same value again (e.g. after flying away from it) still loads it. */
        dme_wr(DME_GS_DISTANCE, v ^ 1u);
        dme_wr(DME_GS_DISTANCE, v);
        start_search();
        xil_printf("GS distance set to %lu m\r\n", (unsigned long)v);
        break;
    case 'v':
        if (parse_uint(s + 1, &v) != 0 || v < 1 || v > 255) { xil_printf("speed must be 1-255 m/s\r\n"); break; }
        dme_wr(DME_GS_SPEED, v);
        xil_printf("GS speed set to %lu m/s: steps 1 km every %lu s%s\r\n", (unsigned long)v,
                   (unsigned long)(1000u / v), v < 24 ? " (below 24 m/s the GS model overflows)" : "");
        break;
    case 't': dme_wr(DME_GS_FLAGS, f & ~GS_AWAY); xil_printf("direction: towards\r\n"); break;
    case 'a': dme_wr(DME_GS_FLAGS, f | GS_AWAY);  xil_printf("direction: away\r\n"); break;
    case 'f':
        dme_wr(DME_GS_FLAGS, f ^ GS_FLY);
        xil_printf("fly %s\r\n", (f & GS_FLY) ? "off" : "on");
        break;
    case 'e':
        if (parse_uint(s + 1, &v) != 0 || v > 100) { xil_printf("efficiency must be 0-100\r\n"); break; }
        dme_wr(DME_GS_EFF, v);
        xil_printf("reply efficiency %lu %%\r\n", (unsigned long)v);
        break;
    case 'q':
        if (parse_uint(s + 1, &v) != 0 || v > 4095) { xil_printf("squitter rate must be 0-4095\r\n"); break; }
        if (v) dme_wr(DME_GS_SQ_RATE, v);
        dme_wr(DME_GS_FLAGS, v ? (f | GS_SQUITTER) : (f & ~GS_SQUITTER));
        xil_printf(v ? "squitter on, %lu pps\r\n" : "squitter off\r\n", (unsigned long)v);
        break;
    case 'w':
        if (parse_uint(s + 1, &v) != 0 || v < 500 || v > 1000) { xil_printf("width must be 500-1000 cycles\r\n"); break; }
        set_width(v);
        dme_wr(DME_SPACING, 1200);
        xil_printf("pulse width %lu cycles, spacing 1200\r\n", (unsigned long)v);
        break;
    case 'i':                                   /* ILA capture strobe period (dbg_ila_cap) */
        if (parse_uint(s + 1, &v) != 0 || v < 1 || v > 1000) { xil_printf("ILA step must be 1-1000 cycles\r\n"); break; }
        dme_wr(DME_ILA_DECIM, v);
        xil_printf("ILA: one sample every %lu cycles, 16384 samples = %lu us\r\n",
                   (unsigned long)v, (unsigned long)(16384u * v / 100u));
        break;
    case 'c': calibrate(); break;
    case 'r': start_search(); xil_printf("searching\r\n"); break;
    case 'x':                                   /* debug: receiver input */
        v = dme_rd(DME_CTRL) ^ DME_CTRL_SRC;
        dme_wr(DME_CTRL, v);
        xil_printf("receiver input: %s (recalibrate with c)\r\n",
                   (v & DME_CTRL_SRC) ? "o_gs_pulse (square)" : "o_gs_out (demodulated)");
        break;
    case 's':
        reporting = !reporting;
        xil_printf("report %s\r\n", reporting ? "on" : "paused, s to resume");
        break;
    default: help(); break;
    }
}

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

/* ---------------- main ---------------- */
int main(void)
{
    XTime now, next;
    window_t w;
    u32 id = dme_rd(DME_ID);

    xil_printf("\r\n=== Aircraft DME + ground station ===\r\n");
    if (id != 0x444D4502u) {
        xil_printf("dme_aircraft not found at 0x%08lx (read 0x%08lx). Wrong bitstream?\r\n",
                   (unsigned long)DME_BASE, (unsigned long)id);
        return 1;
    }

    /* aircraft defaults (also the reset values) */
    dme_wr(DME_CTRL, 0);
    set_width(700);
    dme_wr(DME_SPACING, 1200);
    dme_wr(DME_JITTER, JITTER_MASK);
    dme_wr(DME_WINDOW, WINDOW_CYC);
    set_rate(SEARCH_PPS);
    /* ground station: 0 m, standing, 100 %, no squitter */
    dme_wr(DME_GS_DISTANCE, 0);
    dme_wr(DME_GS_SPEED, 200);
    dme_wr(DME_GS_FLAGS, 0);
    dme_wr(DME_GS_EFF, 100);
    dme_wr(DME_GS_SQ_RATE, 2500);
    dme_wr(DME_STATUS, 1);

    if (intc_init() != 0 || intc_connect(DME_IRQ_ID, dme_isr, NULL) != 0)
        xil_printf("interrupt setup FAILED\r\n");
    dme_wr(DME_CTRL, DME_CTRL_TX | DME_CTRL_RX | DME_CTRL_IRQ);

    calibrate();
    help();

    XTime_GetTime(&next);
    next += COUNTS_PER_SECOND;
    while (1) {
        poll_uart();
        while (pop_window(&w))
            process(&w);
        XTime_GetTime(&now);
        if (now >= next) {
            next += COUNTS_PER_SECOND;
            if (reporting && line_len == 0)
                report();
            sec_windows = sec_replies = sec_pairs = 0;
        }
    }
    return 0;
}
