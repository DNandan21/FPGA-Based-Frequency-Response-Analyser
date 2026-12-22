/* ========================================================================
 * FRA INTEGRATED V2.3 - MAIN APPLICATION WITH STAGE DIAGNOSTICS
 * Xilinx SDK 2018.3 | Zynq-7000 Cortex-A9 | PL clock = 100 MHz
 *
 * Replace helloworld.c with this entire file. Keep the matching HDF/BSP.
 * Edit Section 1 only for normal tests. No XSpi, GPIO, lwIP or Kiss FFT
 * libraries are required: DDS, SPI, ADC acquisition and FFT run in PL.
 * All four optional manual operations are disabled for the initial test.
 * Read-only ADC status/PN2 diagnostics are enabled.
 * Matches the PS-controlled boot RTL with ACQ ID 0x46524113.
 * No undocumented AXI diagnostic registers are accessed.
 * First test assumes a freshly programmed FPGA and approved DUT wiring.
 * ======================================================================== */

#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_cache.h"
#include "xtime_l.h"
#include "xparameters.h"

/* ===================== SECTION 1: USER SETTINGS ======================== */

/* ---- 1A. Frequency sweep (integer millihertz, NOT MHz) -----------------
 * START_FREQ_MHZ and STOP_FREQ_MHZ: 100..1000000 inclusive.
 * 100 = 0.1 Hz; 1000 = 1 Hz; 10000 = 10 Hz; 100000 = 100 Hz;
 * 900000 = 900 Hz; 1000000 = 1000 Hz.
 * Equal START and STOP: single-frequency measurement.
 * START < STOP: sweep including both endpoints.
 * START > STOP or zero: invalid.
 * STEP_FREQ_MHZ: at least 100 (0.1 Hz); must exactly divide STOP - START.
 * Examples: 100 = 0.1 Hz, 1000 = 1 Hz, 100000 = 100 Hz.
 * Example sweep 900 to 1000 Hz: START=900000, STOP=1000000, STEP=100000.
 * Single frequency: keep STEP=100 even though no step is taken.
 * Maximum number of frequency points: 10000. */
#define START_FREQ_MHZ      100000U
#define STOP_FREQ_MHZ       100000U
#define STEP_FREQ_MHZ       100U

/* ---- 1B. Number of cycles and output amplitude ------------------------
 * NUM_CYCLES: 1..65536 accepted by this application's validation.
 * 0 = invalid; 1 = one complete sine cycle at each frequency;
 * 3 = three cycles; 10 = ten cycles, etc.
 * Nominal time per point = NUM_CYCLES / frequency in Hz, plus PL overhead.
 * Cycle-record memory is a 4096-entry ring; older cycle records can be
 * overwritten. Best-result memory holds one record per frequency (10000).
 * AMPLITUDE_MVPP: integer millivolts peak-to-peak.
 * 0 = rejected by this application; 100 = 0.1 Vpp; 1000 = 1 Vpp;
 * 1300 = 1.3 Vpp; 2000 = 2 Vpp; 3000 = 3 Vpp.
 * For bipolar output, 1000 gives approximately -0.5 V to +0.5 V.
 * Software limit: 1 mVpp through the selected full span (5000, 10000,
 * 10000, 20000, 30000 mVpp for codes 0, 1, 2, 3, 4).
 * Actual DUT and ADC safe voltage limits may be much lower. */
#define NUM_CYCLES          10U
#define AMPLITUDE_MVPP      1000U

/* ---- 1C. DAC span selection -------------------------------------------
 * 0 = 0 to +5 V; sine centered at +2.5 V
 * 1 = 0 to +10 V; sine centered at +5 V
 * 2 = -5 to +5 V; sine centered at 0 V
 * 3 = -10 to +10 V; sine centered at 0 V (default)
 * 4 = -15 to +15 V; sine centered at 0 V
 * All five RTL span codes are available; nondefault spans require
 * explicit board/DUT approval (ALLOW_OTHER_DAC_SPANS=1).
 * Do not use unipolar spans with a DUT expecting zero DC bias.
 * Other codes: invalid. Span is the conversion range, not sine amplitude. */
#define DAC_RANGE_SEL       3U
#define ALLOW_OTHER_DAC_SPANS 0U /* 0: only 2/3; 1: permit all five */

/* ---- 1D. Independent DAC and ADC SPI clock speeds ----------------------
 * Applies separately to DAC_SPI_SEL and ADC_SPI_SEL:
 * 0 = 32 MHz (default); 1 = 24 MHz; 2 = 16 MHz;
 * 3 = 10 MHz; 4 = 8 MHz; any other value = invalid.
 * Example: DAC_SPI_SEL=2 and ADC_SPI_SEL=0 gives DAC 16 MHz, ADC 32 MHz.
 * ADC boot/reset starts only after PS sets ADC_SPI_SEL and requests boot.
 * Change only while idle. Physical interface timing needs hardware validation. */
#define DAC_SPI_SEL         0U
#ifndef ADC_SPI_SEL
#define ADC_SPI_SEL         4U   /* 8 MHz before boot; editable */
#endif

/* ---- 1E. ADC input routing --------------------------------------------
 * Logical CH2 = TCMD (reference); logical CH1 = feedback; fixed in PL.
 * TCMD_MUX and FEEDBACK_MUX each hold an 8-bit hexadecimal value 0xPN.
 * P = positive input selector, N = negative input selector.
 * 1 = AI1P/AI1N, 2 = AI2P/AI2N, 3 = AI3P/AI3N, 4 = AI4P/AI4N
 * (P nibble selects the positive terminal, N the negative terminal).
 * Differential examples: 0x11, 0x22, 0x33, 0x44 for pairs 1,2,3,4.
 * Mixed signal selectors are accepted by the software in differential mode.
 * Single-ended: one nibble must be 1..4 and the other 0 or 7.
 * 0x17 = AI1P versus selector 7 (AICOM in Sir's code);
 * 0x37 = AI3P versus selector 7; 0x71 reverses signal/reference polarity.
 * Selector 0 is also accepted by software, but its physical reference
 * connection must be verified before use. Other selector codes rejected.
 * Never assume an input is grounded merely because its selector is 0 or 7.
 * Confirm actual board wiring and reference connection with Sir. */
#define TCMD_MUX            0x11U
#define FEEDBACK_MUX        0x33U

/* ---- 1F. Input mode for each channel ----------------------------------
 * TCMD_DIFFERENTIAL and FB_DIFFERENTIAL:
 * 0 = single-ended mode: signal versus approved reference; change MUX too.
 * 1 = differential mode: positive and negative signal terminals.
 * Any other value = invalid. Mode and MUX must agree. */
#define TCMD_DIFFERENTIAL   1U
#define FB_DIFFERENTIAL     1U

/* ---- 1G. ADC programmable gain (PGA) ----------------------------------
 * TCMD_PGA and FB_PGA independently select the ADC gain override.
 * 0 = 0.2x; 1 = 0.4x; 2 = 0.8x; 3 = 1x (default, Sir's setting).
 * Codes 4..7 are not permitted by this C application's validation.
 * These ratios are consistent with the RTL's PGA compensation table.
 * Higher PGA gain reduces the usable input range; avoid ADC clipping.
 * Override switches in 1N select manual or automatic gain. */
#define TCMD_PGA            3U
#define FB_PGA              3U

/* ---- 1H. Diagnostics and UART progress --------------------------------
 * ADC_DIAGNOSTICS: 0 = skip optional idle ADC status/ID register reads;
 *                  1 = perform, print and validate both reads before acquisition.
 * PRINT_PROGRESS:  0 = no periodic sweep progress messages;
 *                  1 = print progress at PROGRESS_MS intervals.
 * Use only 0 or 1 for these flags. Final FRA results print in either case.
 * CONFIG_TIMEOUT_MS: positive milliseconds allowed for each configuration
 * wait; 3000 = 3 seconds, 5000 = 5 seconds. Zero gives no useful wait.
 * PROGRESS_MS: positive UART reporting interval; 250 = 0.25 seconds,
 * 1000 = 1 second. Zero causes continuous progress printing if enabled. */
#define ADC_DIAGNOSTICS     1U
#define PRINT_PROGRESS      1U
#define CONFIG_TIMEOUT_MS   3000U
#define PROGRESS_MS         250U

/* Debug controls: 0 = disabled, 1 = enabled.
 * DEBUG_AXI_WRITES=1 traces AXI writes and verification; 0 keeps logs concise.
 * No logging on every polling read. Actual failures always print details.
 * Status dump reads known registers only; no extra SPI transactions.
 * Sweep snapshots print on status/count changes, limited to 20 ms intervals.
 * UART logging changes CPU timing, not the requested PL waveform. */
#define DEBUG_AXI_WRITES     0U
#define DEBUG_STATUS_DUMP    1U
#define DEBUG_SWEEP_TRACE    0U
#define DEBUG_SWEEP_MS       20U

/* ---- 1I. Operation selection ------------------------------------------
 * Each ENABLE flag: 0 = skip; 1 = execute. Other values invalid.
 * ENABLE_SWEEP=1: acquire ADC pairs, generate sine, analyze, print best
 * cycle per frequency. 0: manual diagnostics only; no ADC conversions
 * or sine sweep requested. PS explicitly requests PL boot in either mode.
 * Manual operations execute before acquisition starts, in order:
 * DAC write, DAC read, ADC write, ADC read. Optional ADC diagnostics
 * (1H) additionally read status and ID. All manual operations are idle-only.
 * Manual writes can alter analog voltages or ADC calibration. Enable them
 * only with approved wiring/settings. ADC automatic setup may overwrite
 * manual register writes when a subsequent sweep begins.
 */
#define ENABLE_SWEEP            1U
#define ENABLE_DAC_MANUAL_WRITE 0U
#define ENABLE_DAC_MANUAL_READ  0U
#define ENABLE_ADC_MANUAL_WRITE 0U
#define ENABLE_ADC_MANUAL_READ  0U

/* ---- 1J. DAC manual write ---------------------------------------------
 * DAC_WRITE_COMMAND is the actual 8-bit SPI command, NOT AXI offset.
 * High nibble: 0=input register (PL pulses LDAC), 1=channel settings,
 * 2/3=channel offset/gain-related commands, 4=write+update.
 * Low nibble: 2*channel (0,2,4,6,8,A,C,E for channels 0..7).
 * Examples: 0x40=write+update CH0; 0x42=write+update CH1.
 * RTL rejects commands 1/2/3 targeting CH0 (including sequential batches).
 * Global commands (e.g. reset/power-up) are not exposed by this RTL.
 * DAC_WRITE_MODE: 0=repeat same address; 1=increment by 2 per word.
 * DAC_WRITE_WORD_COUNT: 1..256, each word is 16 bits (2 payload bytes).
 * Sequential batches must fit within channels 0..7 of one command type.
 * Enter exactly WORD_COUNT raw 16-bit codes in the array; no mV conversion.
 * 0x8000 is approximately zero for a bipolar span; for unipolar it is
 * midspan, NOT zero. 0x0000 and 0xFFFF are near the span endpoints.
 * Default disabled example: CH0, midscale in the default bipolar span.
 */
#define DAC_WRITE_COMMAND      0x40U
#define DAC_WRITE_MODE         0U
#define DAC_WRITE_WORD_COUNT   1U
static const u32 DAC_WRITE_WORDS[] = { 0x8000U };

/* ---- 1K. DAC manual read ----------------------------------------------
 * DAC_READ_COMMAND: 0x80/0x82/.../0x8E = channel data read commands;
 * 0x90/0x92/.../0x9E = channel configuration read commands.
 * RTL also accepts even 0xA0..0xAE, 0xB0..0xBE and global 0xF0..0xF7.
 * Consult the device register map for the meaning of other commands.
 * CHECK_DAC_MANUAL_READ: 0=print only; 1=compare against expected word.
 * Default expected 0x0003 is the CH0 span configuration example.
 */
#define DAC_READ_COMMAND       0x90U
#define CHECK_DAC_MANUAL_READ  0U
#define DAC_READ_EXPECTED      0x0003U

/* ---- 1L. ADC manual write ---------------------------------------------
 * CHANNEL: 0..15 logical channel selector (CH2=TCMD, CH1=feedback).
 * ADDRESS: unshifted 13-bit ADC register address; e.g. 0x32, NOT 0x8064.
 * WIDE: 0=16-bit transaction; 1=24-bit transaction.
 * DATA: 0..0xFFFF (16-bit), or 0..0xFFFFFF (24-bit).
 * RTL permits 16-bit writes at 0x20..0x24, 0x2A..0x2C, 0x2F,
 * 0x32, 0x33, 0x37, plus 0x30 only if (DATA & 0x40C0)==0.
 * RTL permits 24-bit writes at 0x50..0x6F and 0x80..0xAD.
 * Default example writes zero to global alarm enable (0x32), disabled.
 * Do not alter protocol format or calibration without approval.
 * Manual completion means SPI transfer finished, not physical readback.
 */
#define ADC_WRITE_CHANNEL      2U
#define ADC_WRITE_ADDRESS      0x32U
#define ADC_WRITE_WIDE         0U
#define ADC_WRITE_DATA         0x0000U

/* ---- 1M. ADC manual read ----------------------------------------------
 * CHANNEL: 0..15; ADDRESS: unshifted 13-bit register address.
 * WIDE: 0=16-bit; 1=24-bit.
 * RTL permits 16-bit reads at 0x20..0x27, 0x29..0x37, 0x7C..0x7F.
 * RTL permits 24-bit reads at 0x40..0x6F, 0x80..0xAD.
 * Examples: 0x31=system status, 0x7C=part number PN2, 0x20=channel config,
 * 0x42=CH2 conversion data (24-bit; may be stale while ADC idle).
 * CHECK_ADC_MANUAL_READ: 0=print only; 1=compare masked returned value.
 * MASK permits checking only stable bits (e.g. CHIP_READY=0x2000).
 * EXPECTED is compared after applying MASK to both values.
 */
#define ADC_READ_CHANNEL       2U
#define ADC_READ_ADDRESS       0x31U
#define ADC_READ_WIDE          0U
#define CHECK_ADC_MANUAL_READ  0U
#define ADC_READ_EXPECTED      0x2000U
#define ADC_READ_MASK          0x2000U

/* ---- 1N. ADC PGA override selection -----------------------------------
 * 0 = automatic RTL choice (differential code 1, single-ended code 0).
 * 1 = use explicit TCMD_PGA/FB_PGA from 1G (default).
 */
#define TCMD_PGA_OVERRIDE      1U
#define FB_PGA_OVERRIDE        1U

/* Fixed in PL, not user settings: nominal ADC conversion rate 36 kSPS
 * (two sequential conversions per pair); actual pair timing is measured.
 * FFT length is automatically selected by PL. No software FFT required. */

/* ===================== SECTION 2: AXI REGISTER MAP ===================== */

#define ACQ_BASE            0x43C00000U
#define GEN_BASE            0x43C10000U

#define G_CONTROL           0x000U
#define G_STATUS            0x004U
#define G_START_FREQ        0x008U
#define G_STOP_FREQ         0x00CU
#define G_STEP_FREQ         0x010U
#define G_NUM_CYCLES        0x014U
#define G_CURRENT_FREQ      0x018U
#define G_DAC_READ_ADDR     0x01CU
#define G_DAC_READ_CTRL     0x020U
#define G_DAC_READ_STATUS   0x024U
#define G_DAC_READ_DATA     0x028U
#define G_AMPLITUDE         0x02CU
#define G_DAC_WRITE_ADDR    0x030U
#define G_DAC_WRITE_COUNT   0x034U
#define G_DAC_WRITE_CTRL    0x038U
#define G_DAC_WRITE_STATUS  0x03CU
#define G_DAC_WRITE_MODE    0x040U
#define G_DAC_BYTES_DONE    0x044U
#define G_DAC_BUFFER        0x100U
#define G_DAC_RANGE         0x048U
#define G_SPI_SEL           0x04CU
#define G_RANGE_STATUS      0x050U
#define G_SPI_STATUS        0x054U

#define G_READY             0x01U
#define G_BUSY              0x02U
#define G_INIT_DONE         0x04U
#define G_DONE              0x08U
#define G_ERRORS            0xF0U

#define A_ID                0x00U
#define A_STATUS            0x04U
#define A_BEST_COUNT        0x08U
#define A_CYCLE_COUNT       0x0CU
#define A_BEST_INDEX        0x10U
#define A_FREQ              0x14U
#define A_GAIN              0x18U
#define A_PHASE             0x1CU
#define A_FLAGS             0x20U
#define A_QUALITY           0x24U
#define A_PAIR_TICKS        0x4CU
#define A_ACTIVE_PGA        0x50U
#define A_LAST_TICKS        0x54U
#define A_MAX_TICKS         0x58U
#define A_CONTROL           0x60U
#define A_MUX               0x64U
#define A_RATE              0x68U    /* Read only: fixed DRO and delay */
#define A_MAN_CONFIG        0x6CU
#define A_MAN_DATA          0x70U
#define A_MAN_STATUS        0x74U
#define A_MAN_RESULT        0x78U
#define A_RANGE             0x7CU
#define A_SPI_SEL           0x80U
#define A_SPI_STATUS        0x84U
#define A_BOOT              0x88U /* write 1 to start; read pending/active/done/fault */
#define A_DIAG_META         0x8CU /* last header, bits, FSM step, valid */
#define A_DIAG_RX_LO        0x90U
#define A_DIAG_RX_HI        0x94U
#define A_DIAG_STATUS       0x98U /* [31:16] post-reset status; [15:0] initial status */
#define A_DIAG_PN2          0x9CU /* [18:16] validity bits; [15:0] PN2 */

/* These are physical ADC register values, NOT AXI register offsets. */
#define ADC_CHIP_READY      0x2000U
#define ADC_PN2_EXPECTED    0x7338U
#define ACQ_EXPECTED_ID     0x46524113U

#define A_READY             0x001U
#define A_CAPTURE           0x002U
#define A_PROCESSING        0x004U
#define A_COMPLETE          0x008U
#define A_FAULT             0x010U
#define A_OVERFLOW          0x020U
#define A_INDEX_VALID       0x040U
#define A_DEADLINE          0x100U
#define A_ERRORS            (A_FAULT | A_OVERFLOW | A_DEADLINE)

#define A_RUN               0x01U    /* A_CONTROL read/write bit 0 */
#define A_SWEEP_ACTIVE      0x02U
#define A_MAN_READY         0x04U
#define A_FREQ_READY        0x08U
#define RECORD_VALID        0x80000000U
#define BEST_DEPTH          10000U

/* ===================== SECTION 3: LOW-LEVEL HELPERS ==================== */

static const char *debug_stage = "startup";
static void checkpoint(const char *name)
{
    debug_stage = name;
    xil_printf("\r\n[STAGE %s]\r\n", name);
}

static u32 rd(u32 base, u32 offset)
{
    return Xil_In32(base + offset);
}

static void wr(u32 base, u32 offset, u32 value)
{
    if (DEBUG_AXI_WRITES)
        xil_printf("[AXI WRITE BEGIN] addr=0x%x data=0x%x\r\n", base + offset, value);
    Xil_Out32(base + offset, value);
    if (DEBUG_AXI_WRITES)
        xil_printf("[AXI WRITE END] addr=0x%x\r\n", base + offset);
}

static XTime now_ticks(void)
{
    XTime t;
    XTime_GetTime(&t);
    return t;
}

/* Divide before multiplying to avoid overflow for very long sweeps. */
static u64 elapsed_ms(XTime start)
{
    u64 ticks = (u64)(now_ticks() - start);
    u64 rate = (u64)COUNTS_PER_SECOND;
    return (ticks / rate) * 1000ULL +
           ((ticks % rate) * 1000ULL) / rate;
}

/* Read-only snapshots. Do not attempt these if an AXI access itself hangs. */
static void debug_dump(void)
{
    u32 g, a, c, speed, man, period, meta, raw_lo, raw_hi, status_words, pn2;
    unsigned stage = 0U;

    if (!DEBUG_STATUS_DUMP) return;
    g = rd(GEN_BASE, G_STATUS);
    a = rd(ACQ_BASE, A_STATUS);
    c = rd(ACQ_BASE, A_CONTROL);
    speed = rd(ACQ_BASE, A_SPI_STATUS);
    man = rd(ACQ_BASE, A_MAN_STATUS);
    period = rd(ACQ_BASE, A_PAIR_TICKS);
    xil_printf("GEN status=0x%x (init=%d, ready=%d, busy=%d, done=%d, errors=0x%x)\r\n",
               g, !!(g&G_INIT_DONE), !!(g&G_READY), !!(g&G_BUSY), !!(g&G_DONE), g&G_ERRORS);
    xil_printf("ACQ status=0x%x (ready=%d, fault=%d, overflow=%d, deadline=%d)\r\n",
               a, !!(a&A_READY), !!(a&A_FAULT), !!(a&A_OVERFLOW), !!(a&A_DEADLINE));
    xil_printf("ADC control=0x%x (run=%d, manual-ready=%d, frequency-ready=%d)\r\n",
               c, !!(c&A_RUN), !!(c&A_MAN_READY), !!(c&A_FREQ_READY));
    xil_printf("ADC SPI selection=%d, speed-status=0x%x, manual-status=0x%x\r\n",
               rd(ACQ_BASE,A_SPI_SEL), speed, man);
    xil_printf("ADC pair ticks=%d; results=%d, cycles=%d\r\n",
               period, rd(ACQ_BASE,A_BEST_COUNT), rd(ACQ_BASE,A_CYCLE_COUNT));

    if (debug_stage[0] >= '0' && debug_stage[0] <= '9' &&
        debug_stage[1] >= '0' && debug_stage[1] <= '9')
        stage = (unsigned)(debug_stage[0]-'0')*10U + (unsigned)(debug_stage[1]-'0');
    if (a & A_FAULT) {
        if (stage == 5U || stage == 6U)
            xil_printf("CAUSE: PL ADC boot fault: CHIP_READY polling or PN2 verification failed.\r\n");
        else if (stage == 8U)
            xil_printf("CAUSE: PL ADC setup/readback or conversion-channel polling failed.\r\n");
        else
            xil_printf("CAUSE: PL reports an ADC acquisition fault.\r\n");
    } else if (stage == 5U || stage == 6U) {
        xil_printf("CAUSE: ADC startup did not reach the requested state within the timeout.\r\n");
    }
    {
        /* Also capture the last completed transaction for a timeout without fault. */
        meta=rd(ACQ_BASE,A_DIAG_META);
        raw_lo=rd(ACQ_BASE,A_DIAG_RX_LO);
        raw_hi=rd(ACQ_BASE,A_DIAG_RX_HI);
        status_words=rd(ACQ_BASE,A_DIAG_STATUS);
        pn2=rd(ACQ_BASE,A_DIAG_PN2);
        xil_printf("ADC boot flags=0x%x, last valid=%d, step=%d, wire header=0x%x, clocks=%d\r\n",
                   rd(ACQ_BASE,A_BOOT), !!(meta & 0x20000000U), (meta>>23)&63U,
                   meta&0xffffU,(meta>>16)&127U);
        xil_printf("ADC raw RX high=0x%x low=0x%x, native16=0x%x, shifted candidate=0x%x\r\n",
                   raw_hi,raw_lo,(raw_lo>>8)&0xffffU,(raw_lo>>7)&0xffffU);
        xil_printf("ADC readbacks: initial=0x%x post-reset=0x%x PN2=0x%x valid-mask=0x%x\r\n",
                   status_words&0xffffU,status_words>>16,pn2&0xffffU,(pn2>>16)&7U);
    }
    if (a & A_OVERFLOW) xil_printf("CAUSE: Acquisition buffer overflow.\r\n");
    if (a & A_DEADLINE) xil_printf("CAUSE: FPGA processing deadline missed.\r\n");
    if (g & G_ERRORS) xil_printf("CAUSE: Generator reports RTL error bits 0x%x.\r\n",g&G_ERRORS);
}

static int wait_bits(u32 base, u32 reg, u32 mask, u32 expected)
{
    XTime start = now_ticks();
    u32 value;
    if (DEBUG_AXI_WRITES) xil_printf("[WAIT BEGIN] addr=0x%x mask=0x%x expected=0x%x timeout=%d ms\r\n",
               base + reg, mask, expected, CONFIG_TIMEOUT_MS);
    do {
        value = rd(base, reg);
        if (base == ACQ_BASE && (rd(ACQ_BASE, A_STATUS) & A_FAULT))
            break;
        if ((value & mask) == expected) {
            if (DEBUG_AXI_WRITES) xil_printf("[WAIT PASS] addr=0x%x value=0x%x elapsed=%d ms\r\n",
                       base + reg, value, (u32)elapsed_ms(start));
            return 0;
        }
    } while (elapsed_ms(start) < CONFIG_TIMEOUT_MS);

    xil_printf("FAIL: %s wait at AXI 0x%x: actual=0x%x, mask=0x%x, expected=0x%x\r\n",
               (base == ACQ_BASE && (rd(ACQ_BASE,A_STATUS)&A_FAULT)) ? "ADC fault" : "timeout",
               base + reg, value, mask, expected);
    return -1;
}

static int write_verify(u32 base, u32 reg, u32 value)
{
    u32 actual;
    wr(base, reg, value);
    if (DEBUG_AXI_WRITES) xil_printf("[VERIFY BEGIN] addr=0x%x\r\n", base + reg);
    actual = rd(base, reg);
    if (DEBUG_AXI_WRITES) xil_printf("[VERIFY END] actual=0x%x expected=0x%x\r\n", actual, value);
    if (actual != value) {
        xil_printf("REGISTER MISMATCH: base=0x%x offset=0x%x wanted=0x%x got=0x%x\r\n",
                   base, reg, value, actual);
        return -1;
    }
    return 0;
}

/* xil_printf does not reliably support floating point or field padding.
 * Print a signed fixed-point value with exactly three fractional digits. */
static void print_milli(s32 value)
{
    u32 magnitude = (value < 0) ? (0U - (u32)value) : (u32)value;
    u32 fraction = magnitude % 1000U;

    if (value < 0)
        xil_printf("-");
    xil_printf("%d.", magnitude / 1000U);
    xil_printf("%d%d%d", fraction / 100U,
               (fraction / 10U) % 10U, fraction % 10U);
}

static void print_us(u32 ticks)
{
    /* 100 MHz PL: one tick = 0.01 microseconds. */
    xil_printf("%d.%d%d us", ticks / 100U,
               (ticks / 10U) % 10U, ticks % 10U);
}

static u32 point_count(void)
{
    return (STOP_FREQ_MHZ - START_FREQ_MHZ) / STEP_FREQ_MHZ + 1U;
}

static int mux_valid(u32 mux, u32 differential)
{
    u32 p = (mux >> 4) & 15U;
    u32 n = mux & 15U;
    int ps = p >= 1U && p <= 4U;
    int ns = n >= 1U && n <= 4U;
    int pr = p == 0U || p == 7U;
    int nr = n == 0U || n == 7U;
    return mux <= 255U && (differential ? (ps && ns) :
                           ((ps && nr) || (pr && ns)));
}

/* Match the actual RTL access whitelist before issuing AXI writes. */
static int adc_access_allowed(u32 channel, u32 a, u32 read, u32 wide, u32 data)
{
    if (channel > 15U || wide > 1U || a > 0x1FFFU ||
        data > (wide ? 0xFFFFFFU : 0xFFFFU)) return 0;
    if (wide) {
        if (read) return (a >= 0x40U && a <= 0x6FU) ||
                         (a >= 0x80U && a <= 0xADU);
        return (a >= 0x50U && a <= 0x6FU) || (a >= 0x80U && a <= 0xADU);
    }
    if (read) return (a >= 0x20U && a <= 0x27U) ||
                     (a >= 0x29U && a <= 0x37U) || (a >= 0x7CU && a <= 0x7FU);
    return (a >= 0x20U && a <= 0x24U) || (a >= 0x2AU && a <= 0x2CU) ||
           a == 0x2FU || a == 0x32U || a == 0x33U || a == 0x37U ||
           (a == 0x30U && !(data & 0x40C0U));
}

static int validate_manual_settings(void)
{
    u32 i, command, channel;
    if (ENABLE_SWEEP > 1U || ENABLE_DAC_MANUAL_WRITE > 1U ||
        ENABLE_DAC_MANUAL_READ > 1U || ENABLE_ADC_MANUAL_WRITE > 1U ||
        ENABLE_ADC_MANUAL_READ > 1U || ADC_DIAGNOSTICS > 1U ||
        PRINT_PROGRESS > 1U || CHECK_DAC_MANUAL_READ > 1U ||
        CHECK_ADC_MANUAL_READ > 1U || TCMD_PGA_OVERRIDE > 1U ||
        FB_PGA_OVERRIDE > 1U || ALLOW_OTHER_DAC_SPANS > 1U ||
        !CONFIG_TIMEOUT_MS || !PROGRESS_MS) return -1;
    if (ENABLE_DAC_MANUAL_WRITE) {
        command = DAC_WRITE_COMMAND >> 4;
        channel = (DAC_WRITE_COMMAND >> 1) & 7U;
        if (command > 4U || (DAC_WRITE_COMMAND & 1U) || DAC_WRITE_MODE > 1U ||
            !DAC_WRITE_WORD_COUNT || DAC_WRITE_WORD_COUNT > 256U ||
            DAC_WRITE_WORD_COUNT != sizeof(DAC_WRITE_WORDS)/sizeof(DAC_WRITE_WORDS[0]) ||
            (DAC_WRITE_MODE && channel + DAC_WRITE_WORD_COUNT > 8U) ||
            (channel == 0U && command >= 1U && command <= 3U)) return -1;
        for (i = 0U; i < sizeof(DAC_WRITE_WORDS)/sizeof(DAC_WRITE_WORDS[0]); ++i)
            if (DAC_WRITE_WORDS[i] > 0xFFFFU) return -1;
    }
    if (ENABLE_DAC_MANUAL_READ &&
        !((DAC_READ_COMMAND >= 0x80U && DAC_READ_COMMAND <= 0xBEU &&
           !(DAC_READ_COMMAND & 1U)) ||
          (DAC_READ_COMMAND >= 0xF0U && DAC_READ_COMMAND <= 0xF7U))) return -1;
    if (ENABLE_DAC_MANUAL_READ && DAC_READ_EXPECTED > 0xFFFFU) return -1;
    if (ENABLE_ADC_MANUAL_WRITE && !adc_access_allowed(ADC_WRITE_CHANNEL,
        ADC_WRITE_ADDRESS, 0U, ADC_WRITE_WIDE, ADC_WRITE_DATA)) return -1;
    if (ENABLE_ADC_MANUAL_READ && (!adc_access_allowed(ADC_READ_CHANNEL,
        ADC_READ_ADDRESS, 1U, ADC_READ_WIDE, 0U) ||
        ADC_READ_EXPECTED > (ADC_READ_WIDE ? 0xFFFFFFU : 0xFFFFU) ||
        ADC_READ_MASK > (ADC_READ_WIDE ? 0xFFFFFFU : 0xFFFFU))) return -1;
    return 0;
}

static int validate_settings(void)
{
    u32 span;
    if (START_FREQ_MHZ < 100U || STOP_FREQ_MHZ > 1000000U ||
        STOP_FREQ_MHZ < START_FREQ_MHZ || STEP_FREQ_MHZ < 100U)
        return -1;
    if ((STOP_FREQ_MHZ - START_FREQ_MHZ) % STEP_FREQ_MHZ != 0U)
        return -1;
    if (point_count() > BEST_DEPTH || NUM_CYCLES == 0U || NUM_CYCLES > 65536U)
        return -1;
    if (validate_manual_settings() || DAC_RANGE_SEL > 4U ||
        (!ALLOW_OTHER_DAC_SPANS && DAC_RANGE_SEL != 2U && DAC_RANGE_SEL != 3U))
        return -1;
    { static const u32 spans[] = {5000U,10000U,10000U,20000U,30000U};
      span = spans[DAC_RANGE_SEL]; }
    if (AMPLITUDE_MVPP == 0U || AMPLITUDE_MVPP > span ||
        DAC_SPI_SEL > 4U || ADC_SPI_SEL > 4U)
        return -1;
    if (TCMD_PGA > 3U || FB_PGA > 3U || TCMD_DIFFERENTIAL > 1U ||
        FB_DIFFERENTIAL > 1U || !mux_valid(TCMD_MUX, TCMD_DIFFERENTIAL) ||
        !mux_valid(FEEDBACK_MUX, FB_DIFFERENTIAL))
        return -1;
    return 0;
}

/* ===================== SECTION 4: DAC CONFIGURATION ==================== */

static int configure_dac_option(u32 reg, u32 status_reg, u32 desired)
{
    XTime start;
    u32 status;

    /* Critical for bring-up: do not poll optional configuration status
     * or send another SPI command if active setting already matches. */
    if (DEBUG_AXI_WRITES) xil_printf("[DAC CONFIG] reading offset=0x%x desired=%d\r\n", reg, desired);
    if (rd(GEN_BASE, reg) == desired) {
        if (DEBUG_AXI_WRITES) xil_printf("[DAC CONFIG] already matches; skip configuration wait/write\r\n");
        return 0;
    }

    if (wait_bits(GEN_BASE, status_reg, 0x03U, 0x01U))
        return -1;
    wr(GEN_BASE, reg, desired);
    start = now_ticks();
    do {
        status = rd(GEN_BASE, status_reg);
        if (status & 0x18U)
            break;
        if ((status & 0x06U) == 0x04U && rd(GEN_BASE, reg) == desired)
            return 0;
    } while (elapsed_ms(start) < CONFIG_TIMEOUT_MS);

    xil_printf("DAC CONFIG FAILED: offset=0x%x status=0x%x active=%d\r\n",
               reg, status, rd(GEN_BASE, reg));
    return -1;
}

static int configure_generation(void)
{
    /* INIT_DONE is independent of ADC frequency-ready. Do not wait for
     * generator START_READY until ADC acquisition has started. */
    if (wait_bits(GEN_BASE, G_STATUS, G_INIT_DONE | G_BUSY, G_INIT_DONE))
        return -1;
    xil_printf("PASS: DAC initialization completed digitally (not an analog measurement).\r\n");

    checkpoint("03 DAC speed and span");
    if (configure_dac_option(G_SPI_SEL, G_SPI_STATUS, DAC_SPI_SEL) ||
        configure_dac_option(G_DAC_RANGE, G_RANGE_STATUS, DAC_RANGE_SEL))
        return -1;

    xil_printf("PASS: DAC SPI selection=%d, range selection=%d\r\n",
               rd(GEN_BASE, G_SPI_SEL), rd(GEN_BASE, G_DAC_RANGE));

    checkpoint("04 Generator parameters and AXI readback");
    if (write_verify(GEN_BASE, G_AMPLITUDE, AMPLITUDE_MVPP) ||
        write_verify(GEN_BASE, G_START_FREQ, START_FREQ_MHZ) ||
        write_verify(GEN_BASE, G_STOP_FREQ, STOP_FREQ_MHZ) ||
        write_verify(GEN_BASE, G_STEP_FREQ, STEP_FREQ_MHZ) ||
        write_verify(GEN_BASE, G_NUM_CYCLES, NUM_CYCLES))
        return -1;
    xil_printf("PASS: Generator configuration AXI readbacks match.\r\n");
    return 0;
}

/* ===================== SECTION 5: MANUAL DAC OPERATIONS ================= */

/* Status: bit0 ready, bit1 busy, bit2 done, bit3 error, bit4 rejected. */
static int dac_manual_done(u32 reg)
{
    XTime start = now_ticks();
    u32 status;
    do {
        status = rd(GEN_BASE, reg);
        if (status & 0x18U) break;
        if ((status & 0x06U) == 0x04U) return 0;
    } while (elapsed_ms(start) < CONFIG_TIMEOUT_MS);
    xil_printf("DAC MANUAL FAILED: offset=0x%x status=0x%x\r\n", reg, status);
    return -1;
}

static int manual_dac_write(void)
{
    u32 i;
    if (wait_bits(GEN_BASE, G_DAC_WRITE_STATUS, 3U, 1U)) return -1;
    wr(GEN_BASE, G_DAC_WRITE_CTRL, 6U); /* Clear status and invalidate buffer */
    if (write_verify(GEN_BASE, G_DAC_WRITE_ADDR, DAC_WRITE_COMMAND) ||
        write_verify(GEN_BASE, G_DAC_WRITE_COUNT, 2U * DAC_WRITE_WORD_COUNT) ||
        write_verify(GEN_BASE, G_DAC_WRITE_MODE, DAC_WRITE_MODE)) return -1;
    for (i = 0U; i < DAC_WRITE_WORD_COUNT; ++i)
        wr(GEN_BASE, G_DAC_BUFFER + 4U*i, DAC_WRITE_WORDS[i]);
    wr(GEN_BASE, G_DAC_WRITE_CTRL, 1U);
    if (dac_manual_done(G_DAC_WRITE_STATUS) ||
        rd(GEN_BASE, G_DAC_BYTES_DONE) != 2U * DAC_WRITE_WORD_COUNT) return -1;
    xil_printf("DAC manual write completed: cmd=0x%x bytes=%d\r\n",
               DAC_WRITE_COMMAND, 2U * DAC_WRITE_WORD_COUNT);
    return 0;
}

static int manual_dac_read(void)
{
    u32 value;
    if (wait_bits(GEN_BASE, G_DAC_READ_STATUS, 3U, 1U)) return -1;
    wr(GEN_BASE, G_DAC_READ_CTRL, 2U);
    if (write_verify(GEN_BASE, G_DAC_READ_ADDR, DAC_READ_COMMAND)) return -1;
    wr(GEN_BASE, G_DAC_READ_CTRL, 1U);
    if (dac_manual_done(G_DAC_READ_STATUS)) return -1;
    value = rd(GEN_BASE, G_DAC_READ_DATA) & 0xFFFFU;
    xil_printf("DAC manual read: cmd=0x%x data=0x%x\r\n", DAC_READ_COMMAND, value);
    if (CHECK_DAC_MANUAL_READ && value != DAC_READ_EXPECTED) {
        xil_printf("DAC readback mismatch: expected=0x%x\r\n", DAC_READ_EXPECTED);
        return -1;
    }
    return 0;
}

/* ===================== SECTION 6: ADC CONFIGURATION AND MANUAL ACCESS === */

/* Idle-only ADC SPI transaction. Config bits [18]=wide, [17]=read,
 * [16:13]=logical channel, [12:0]=unshifted register address.
 * Status bits [2]=ready, [1]=done (sticky), [0]=pending.
 * Accepted START clears old done in RTL; new completion sets it.
 */
static int adc_manual_transfer(u32 channel, u32 address, u32 read,
                               u32 wide, u32 data, u32 *value)
{
    u32 control = (wide << 18) | (read << 17) | (channel << 13) | address;
    if (!adc_access_allowed(channel, address, read, wide, data)) return -1;
    if (wait_bits(ACQ_BASE, A_CONTROL, A_RUN | A_SWEEP_ACTIVE | A_MAN_READY,
                  A_MAN_READY) ||
        wait_bits(ACQ_BASE, A_SPI_STATUS, 7U, 5U) ||
        wait_bits(ACQ_BASE, A_MAN_STATUS, 5U, 4U)) return -1;
    if (write_verify(ACQ_BASE, A_MAN_CONFIG, control) ||
        write_verify(ACQ_BASE, A_MAN_DATA, data)) return -1;
    wr(ACQ_BASE, A_MAN_STATUS, 1U);
    if (wait_bits(ACQ_BASE, A_MAN_STATUS, 7U, 6U)) return -1;
    if (rd(ACQ_BASE, A_STATUS) & A_FAULT) return -1;
    *value = rd(ACQ_BASE, A_MAN_RESULT) & (wide ? 0xFFFFFFU : 0xFFFFU);
    return 0;
}

static int manual_adc_write(void)
{
    u32 unused;
    if (adc_manual_transfer(ADC_WRITE_CHANNEL, ADC_WRITE_ADDRESS, 0U,
                            ADC_WRITE_WIDE, ADC_WRITE_DATA, &unused)) return -1;
    xil_printf("ADC manual write completed: CH%d addr=0x%x data=0x%x\r\n",
               ADC_WRITE_CHANNEL, ADC_WRITE_ADDRESS, ADC_WRITE_DATA);
    return 0;
}

static int manual_adc_read(void)
{
    u32 value;
    if (adc_manual_transfer(ADC_READ_CHANNEL, ADC_READ_ADDRESS, 1U,
                            ADC_READ_WIDE, 0U, &value)) return -1;
    xil_printf("ADC manual read: CH%d addr=0x%x data=0x%x\r\n",
               ADC_READ_CHANNEL, ADC_READ_ADDRESS, value);
    if (CHECK_ADC_MANUAL_READ && ((value ^ ADC_READ_EXPECTED) & ADC_READ_MASK)) {
        xil_printf("ADC readback mismatch: expected=0x%x mask=0x%x\r\n",
                   ADC_READ_EXPECTED, ADC_READ_MASK);
        return -1;
    }
    return 0;
}

static int configure_acquisition(void)
{
    u32 range, mux, value, gt, gf;

    checkpoint("05 ADC SPI speed before boot");
    /* The ADC FSM must be waiting for PS, not already transmitting. */
    if ((rd(ACQ_BASE,A_BOOT)&0xFU) != 1U) {
        xil_printf("FAIL: ADC not waiting for explicit boot; reset FPGA/PS before retry.\r\n");
        return -1;
    }
    if (rd(ACQ_BASE, A_SPI_SEL) != ADC_SPI_SEL) {
        if (wait_bits(ACQ_BASE, A_SPI_STATUS, 0x07U, 0x05U))
            return -1;
        wr(ACQ_BASE, A_SPI_SEL, ADC_SPI_SEL);
    }
    if (wait_bits(ACQ_BASE, A_SPI_STATUS, 0x07U, 0x05U))
        return -1;
    value = rd(ACQ_BASE, A_SPI_SEL);
    if (value != ADC_SPI_SEL) {
        xil_printf("FAIL: ADC SPI selection expected=%d actual=%d\r\n",ADC_SPI_SEL,value);
        return -1;
    }

    xil_printf("PASS: ADC SPI clock selection=%d (0=32, 1=24, 2=16, 3=10, 4=8 MHz).\r\n", ADC_SPI_SEL);
    checkpoint("06 ADC reset and physical status/PN2 readback");
    /* Boot cannot start until selection readback and clock stability pass. */
    wr(ACQ_BASE,A_BOOT,1U);
    if (wait_bits(ACQ_BASE,A_BOOT,0xFU,4U) ||
        wait_bits(ACQ_BASE,A_CONTROL,A_RUN | A_SWEEP_ACTIVE | A_MAN_READY,A_MAN_READY))
        return -1;
    value=rd(ACQ_BASE,A_DIAG_STATUS);
    xil_printf("ADC SYS_STATUS0 (0xC062): before reset=0x%x after reset=0x%x\r\n",
               value&0xffffU,value>>16);
    value=rd(ACQ_BASE,A_DIAG_PN2);
    xil_printf("ADC PN2 (0xC0F8)=0x%x expected=0x7338; valid-mask=0x%x\r\n",
               value&0xffffU,(value>>16)&7U);
    if (((value>>16)&7U)!=7U || (value&0xffffU)!=ADC_PN2_EXPECTED) return -1;
    xil_printf("PASS: ADC boot completed; PL accepted CHIP_READY and PN2.\r\n");
    checkpoint("07 ADC mux, PGA and fixed rate");
    mux = (FEEDBACK_MUX << 8) | TCMD_MUX;
    range = (FB_PGA_OVERRIDE << 11) | (TCMD_PGA_OVERRIDE << 10) | (FB_DIFFERENTIAL << 9) |
            (TCMD_DIFFERENTIAL << 8) | (FB_PGA << 4) | TCMD_PGA;
    if (write_verify(ACQ_BASE, A_MUX, mux) ||
        write_verify(ACQ_BASE, A_RANGE, range))
        return -1;

    /* Do NOT write A_RATE: the RTL rejects writes to this register. */
    value = rd(ACQ_BASE, A_RATE);
    if (value != 4U) {
        xil_printf("Unexpected fixed ADC rate/delay word: 0x%x\r\n", value);
        return -1;
    }
    xil_printf("PASS: ADC AXI settings: SPI selection=%d, MUX=0x%x, range=0x%x, DRO=%d\r\n",
               rd(ACQ_BASE, A_SPI_SEL), mux, range, value & 31U);

    if (ENABLE_ADC_MANUAL_WRITE) { checkpoint("07W ADC manual write"); if (manual_adc_write()) return -1; }
    if (ENABLE_ADC_MANUAL_READ) { checkpoint("07R ADC manual read"); if (manual_adc_read()) return -1; }

    if (ADC_DIAGNOSTICS) {
        /* Read actual external ADC registers through the PL SPI master.
         * AXI carries unshifted addresses. PL inserts DEV_ADDR=1, R/W and
         * the trailing zero bit. Do not shift the address in software. */
        checkpoint("07A Physical ADC status and part-number readback");
        xil_printf("Read SYS_STATUS0: ADC reg=0x31, wire command=0xC062\r\n");
        if (adc_manual_transfer(2U, 0x31U, 1U, 0U, 0U, &value))
            return -1;
        xil_printf("SYS_STATUS0=0x%x, CHIP_READY=%d\r\n", value,
                   !!(value & ADC_CHIP_READY));
        if (value == 0xFFFFU || !(value & ADC_CHIP_READY)) {
            xil_printf("FAIL: Invalid physical status; expected CHIP_READY=1, not 0xFFFF.\r\n");
            return -1;
        }
        xil_printf("Read PN2: ADC reg=0x7C, wire command=0xC0F8\r\n");
        if (adc_manual_transfer(2U, 0x7CU, 1U, 0U, 0U, &value))
            return -1;
        xil_printf("PN2=0x%x (expected 0x7338)\r\n", value);
        if (value != ADC_PN2_EXPECTED) {
            xil_printf("FAIL: Physical ADC part-number mismatch.\r\n");
            return -1;
        }
        xil_printf("PASS: Both physical ADC register reads validated.\r\n");
    }

    if (!ENABLE_SWEEP) return 0;

    /* PL configures NAFE registers, verifies readbacks, starts continuous
     * multichannel conversion and waits for a valid TCMD/feedback pair. */
    checkpoint("08 ADC RUN: configuration/readback and first sample pairs");
    xil_printf("PL commands: SYS_CONFIG0 write 0x8060 / read 0xC060; alarm write 0x8064.\r\n");
    gt = TCMD_PGA_OVERRIDE ? TCMD_PGA : (TCMD_DIFFERENTIAL ? 1U : 0U);
    gf = FB_PGA_OVERRIDE ? FB_PGA : (FB_DIFFERENTIAL ? 1U : 0U);
    xil_printf("Expected PL readbacks: SYS_CONFIG0=0x8000, CH_ENABLE=0x0006,\r\n");
    xil_printf("CH2 CONFIG0=0x%x, CH1 CONFIG0=0x%x, both CONFIG1=0x20, CONFIG2=0.\r\n",
               (TCMD_MUX << 8) | (gt << 5) | 0x11U,
               (FEEDBACK_MUX << 8) | (gf << 5) | 0x11U);
    xil_printf("PL checks these readbacks, then polls 0xC062 for conversions.\r\n");
    wr(ACQ_BASE, A_CONTROL, A_RUN);
    if (wait_bits(ACQ_BASE, A_STATUS, A_READY, A_READY))
        return -1;
    xil_printf("PASS: PL verified ADC configuration and acquired valid sample pairs.\r\n");
    xil_printf("Measured ADC pair period: ");
    print_us(rd(ACQ_BASE, A_PAIR_TICKS));
    xil_printf("; active PGA word=0x%x\r\n", rd(ACQ_BASE, A_ACTIVE_PGA));
    return 0;
}

/* ===================== SECTION 7: INTEGRATED SWEEP ===================== */

static u64 sweep_timeout_ms(void)
{
    u32 i;
    u64 duration = 0ULL;
    /* Sum requested durations rather than using slowest frequency for all. */
    for (i = 0U; i < point_count(); ++i) {
        u32 f = START_FREQ_MHZ + i * STEP_FREQ_MHZ;
        duration += ((u64)NUM_CYCLES * 1000000ULL + f - 1U) / f;
    }
    /* Allow PL processing overhead and startup/drain time. */
    return 2ULL * duration + (u64)point_count() * NUM_CYCLES * 2ULL + 5000ULL;
}

static int run_sweep(void)
{
    XTime start, progress;
    u64 timeout = sweep_timeout_ms();
    u32 gs, as;
    XTime trace_time;
    u32 prev_g=~0U, prev_a=~0U, prev_count=~0U, count;

    if (wait_bits(ACQ_BASE, A_CONTROL, A_FREQ_READY, A_FREQ_READY) ||
        wait_bits(GEN_BASE, G_STATUS, G_READY | G_BUSY, G_READY))
        return -1;

    wr(GEN_BASE, G_CONTROL, 2U);     /* Clear previous sticky status */
    gs = rd(GEN_BASE, G_STATUS);
    if (gs & (G_DONE | G_ERRORS)) {
        xil_printf("GEN status did not clear: 0x%x\r\n", gs);
        return -1;
    }

    xil_printf("\r\nStarting integrated FRA sweep\r\n");
    xil_printf("Start=%d mHz, stop=%d mHz, step=%d mHz\r\n",
               START_FREQ_MHZ, STOP_FREQ_MHZ, STEP_FREQ_MHZ);
    xil_printf("Cycles=%d, amplitude=%d mVpp, points=%d\r\n",
               NUM_CYCLES, AMPLITUDE_MVPP, point_count());
    xil_printf("PASS: ADC frequency-ready and generator start-ready.\r\n");
    checkpoint("10 Sweep START");
    start = progress = trace_time = now_ticks();
    wr(GEN_BASE, G_CONTROL, 1U);     /* One start triggers the integrated PL */

    for (;;) {
        gs = rd(GEN_BASE, G_STATUS);
        as = rd(ACQ_BASE, A_STATUS);
        if (DEBUG_SWEEP_TRACE && (prev_g == ~0U || elapsed_ms(trace_time) >= DEBUG_SWEEP_MS)) {
            count = rd(ACQ_BASE, A_CYCLE_COUNT);
            if (gs != prev_g || as != prev_a || count != prev_count) {
                xil_printf("[SWEEP] t=%d ms GEN=0x%x ACQ=0x%x freq=%d mHz cycles=%d best=%d\r\n",
                           (u32)elapsed_ms(start), gs, as, rd(GEN_BASE,G_CURRENT_FREQ),
                           count, rd(ACQ_BASE,A_BEST_COUNT));
                prev_g=gs; prev_a=as; prev_count=count;
            }
            trace_time=now_ticks();
        }
        if ((gs & G_ERRORS) || (as & A_ERRORS)) {
            xil_printf("SWEEP ERROR: GEN=0x%x ACQ=0x%x\r\n", gs, as);
            return -1;
        }
        /* Wait for both generator completion and acquisition result drain. */
        if ((gs & G_DONE) && (as & A_COMPLETE) &&
            !(gs & G_BUSY) && !(as & (A_CAPTURE | A_PROCESSING)))
            break;
        if (elapsed_ms(start) >= timeout) {
            xil_printf("SWEEP TIMEOUT: GEN=0x%x ACQ=0x%x\r\n", gs, as);
            return -1;
        }
        if (PRINT_PROGRESS && elapsed_ms(progress) >= PROGRESS_MS) {
            xil_printf("Progress: %d mHz, results=%d, GEN=0x%x ACQ=0x%x\r\n",
                       rd(GEN_BASE, G_CURRENT_FREQ), rd(ACQ_BASE, A_BEST_COUNT), gs, as);
            progress = now_ticks();
        }
    }
    xil_printf("PASS: Sweep complete. GEN=0x%x ACQ=0x%x\r\n", gs, as);
    /* Successful integrated RTL completes only after the DAC zero frame. */
    return 0;
}

/* ===================== SECTION 8: READ FRA RESULTS ===================== */

static int print_results(void)
{
    u32 count = rd(ACQ_BASE, A_BEST_COUNT);
    u32 cycles = rd(ACQ_BASE, A_CYCLE_COUNT);
    u32 i, f, flags, logn;
    s32 gain, phase, quality;
    int failed = 0;

    xil_printf("\r\nBest results=%d, cycle records=%d\r\n", count, cycles);
    if (count != point_count() || cycles != point_count() * NUM_CYCLES) {
        xil_printf("[COUNT MISMATCH] expected best=%d cycles=%d\r\n", point_count(), point_count()*NUM_CYCLES);
        failed = 1;
    }
    if (count > BEST_DEPTH)
        return -1;

    xil_printf("\r\nLast frame-to-commit latency: ");
    print_us(rd(ACQ_BASE, A_LAST_TICKS));
    xil_printf("\r\nMaximum frame-to-commit latency: ");
    print_us(rd(ACQ_BASE, A_MAX_TICKS));
    xil_printf("\r\n");
    xil_printf("\r\n");
    /* PL quality = minimum of reference/feedback spectral power ratios. */
    xil_printf("Frequency (Hz) - Gain (dB) - Phase (deg) - N - Quality (dB)\r\n");
    for (i = 0U; i < count; ++i) {
        wr(ACQ_BASE, A_BEST_INDEX, i);
        if (wait_bits(ACQ_BASE, A_STATUS, A_INDEX_VALID, A_INDEX_VALID))
            return -1;
        f = rd(ACQ_BASE, A_FREQ);
        gain = (s32)rd(ACQ_BASE, A_GAIN);
        phase = (s32)rd(ACQ_BASE, A_PHASE);
        flags = rd(ACQ_BASE, A_FLAGS);
        quality = (s32)rd(ACQ_BASE, A_QUALITY);
        logn = (flags >> 18) & 15U;
        if (DEBUG_AXI_WRITES) xil_printf("[RECORD] index=%d freq_mHz=%d gain_mdB=%d phase_mdeg=%d flags=0x%x logN=%d\r\n",
                   i, f, gain, phase, flags, logn);

        print_milli((s32)f);
        if ((flags & RECORD_VALID) && logn >= 3U && logn <= 10U) {
            xil_printf(" - "); print_milli(gain);
            xil_printf(" - "); print_milli(phase);
            xil_printf(" - %d - ", 1U << logn); print_milli(quality);
            xil_printf("\r\n");
        } else {
            xil_printf(" - NA - NA - NA - NA\r\n");
            xil_printf("Invalid record: index=%d flags=0x%x\r\n", i, flags);
            failed = 1;
        }
        if (f != START_FREQ_MHZ + i * STEP_FREQ_MHZ) {
            xil_printf("FAIL: Result frequency mismatch at index=%d\r\n",i);
            failed = 1;
        }
    }

    if (rd(ACQ_BASE, A_MAX_TICKS) > 100000U ||
        (rd(ACQ_BASE, A_STATUS) & A_ERRORS))
        failed = 1;
    return failed ? -1 : 0;
}

/* ===================== SECTION 9: MAIN PROGRAM ========================= */

int main(void)
{
    u32 id;
    int results_status;

    Xil_DCacheDisable();
    xil_printf("\r\n========================================\r\n");
    xil_printf(" FRA INTEGRATED V2.3 - HARDWARE TEST\r\n");
    xil_printf("========================================\r\n");
    xil_printf("ACQ base=0x%x, GEN base=0x%x\r\n", ACQ_BASE, GEN_BASE);
    xil_printf("Request: DAC SPI sel=%d, ADC SPI sel=%d (before boot), amplitude=%d mVpp\r\n",
               DAC_SPI_SEL, ADC_SPI_SEL, AMPLITUDE_MVPP);

    if (validate_settings()) {
        xil_printf("Invalid settings. No sweep started.\r\n");
        return 1;
    }

    /* First verify acquisition IP identity before issuing any writes. */
    checkpoint("01 AXI acquisition ID read (if no next line, inspect AXI/PS initialization)");
    id = rd(ACQ_BASE, A_ID);
    xil_printf("ADC/FRA IP ID=0x%x\r\n", id);
    if (id != ACQ_EXPECTED_ID) {
        xil_printf("Incorrect IP ID. Check HDF, bitstream and AXI addresses.\r\n");
        return 1;
    }

    xil_printf("PASS: Acquisition AXI register map ID matches.\r\n");
    checkpoint("02 DAC initialization status");
    if (configure_generation()) goto failure;
    if (ENABLE_DAC_MANUAL_WRITE) { checkpoint("04W DAC manual write"); if (manual_dac_write()) goto failure; }
    if (ENABLE_DAC_MANUAL_READ) { checkpoint("04R DAC manual read"); if (manual_dac_read()) goto failure; }
    checkpoint("05 ADC SPI speed before boot");
    if (configure_acquisition()) goto failure;
    if (!ENABLE_SWEEP) {
        xil_printf("Manual/configuration operations complete; sweep disabled.\r\n");
        xil_printf("Manual DAC output may remain at its last written value.\r\n");
        for (;;) { }
    }
    checkpoint("09 ADC frequency-ready and GEN start-ready");
    if (run_sweep()) goto failure;

    checkpoint("11 Sweep complete; stop ADC");
    /* ADC stop is accepted only after the integrated sweep is inactive. */
    if (wait_bits(ACQ_BASE, A_CONTROL, A_SWEEP_ACTIVE, 0U))
        goto failure;
    wr(ACQ_BASE, A_CONTROL, 0U);
    if (wait_bits(ACQ_BASE, A_CONTROL, A_RUN | A_MAN_READY, A_MAN_READY))
        goto failure;
    xil_printf("ADC stopped. Reading stored FRA results.\r\n");

    checkpoint("12 Read best results and processing latency");
    results_status = print_results();
    if (results_status)
        goto failure;

    xil_printf("\r\nPASS: requested sweep and valid FRA records completed.\r\n");
    xil_printf("Verify analog output, gain and phase using the actual DUT.\r\n");
    for (;;) { }

failure:
    xil_printf("\r\n[FAILED STAGE] %s\r\n", debug_stage);
    debug_dump();
    xil_printf("\r\nTEST FAILED. No automatic retry.\r\n");
    xil_printf("Use approved safe-output/reset procedure before retrying.\r\n");
    /* There is no verified emergency stop command in this register map.
     * Do not write ADC stop during an active sweep; CPU halt is not PL stop. */
    for (;;) { }
}
