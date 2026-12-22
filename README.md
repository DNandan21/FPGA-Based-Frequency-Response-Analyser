# FPGA-Based Frequency Response Analyser (FRA)

**Zynq-7000 | Verilog RTL | DDS | Custom SPI | AXI4-Lite | Adaptive FFT**

Developed during my internship at **Vikram Sarabhai Space Centre (VSSC–ISRO)**, November–December 2026, under the guidance of Shri Jathish J. K.

This project implements an FPGA-based digital transfer function measurement system. The programmable logic (PL) generates a sinusoidal excitation, acquires the reference and feedback signals through external converters, and computes gain and phase. The Zynq processing system (PS) configures the measurement and reads back results through AXI4-Lite.

**Final hardware result:** 991/991 valid frequency measurements with zero invalid records in a 1–100 Hz sweep at 0.1 Hz steps.

![Measured gain and phase response](results/Bode_plot.png)

*Measured response of a nominal 20 Hz low-pass filter. Blue: gain (dB); red: phase (degrees); horizontal axis: frequency (Hz, logarithmic scale).*

## System architecture

```mermaid
flowchart TD
    PS["Zynq PS / C application"] <-->|"AXI4-Lite"| REG["Generation and acquisition register interfaces"]
    REG --> SW["Frequency sweep controller"]
    SW --> DDS["DDS and amplitude scaling"]
    DDS --> FIFO["Asynchronous sample FIFO"]
    FIFO --> DS["Custom DAC SPI controller"]
    DS --> DAC["LTC2686 16-bit DAC"]
    DAC --> REF["Reference / TCMD"]
    REF --> DUT["Device under test"]
    DUT --> FB["Feedback"]
    REF --> ADC["NAFE73388 ADC"]
    FB --> ADC
    ADC --> AS["Custom ADC SPI / sample pairing"]
    AS --> SYNC["Cycle synchronization and adaptive N"]
    SW -->|"Frequency / cycle timing"| SYNC
    SYNC --> BUF["Sample buffers"]
    BUF --> FFT["FFT: reference, then feedback"]
    FFT --> DSP["Gain, phase and quality computation"]
    DSP --> BEST["Best-result selector and result buffers"]
    BEST --> REG
```

### Vivado block design

![Zynq integrated block design](images/Block_Design%20%281%29.png)

## Hardware and design specifications

| Parameter | Specification |
|---|---|
| FPGA / SoC | Xilinx Zynq-7000 XC7Z020 (xc7z020clg400-1) |
| Development environment | Vivado 2018.3 and Xilinx SDK |
| RTL | Verilog HDL |
| Main PL / AXI clock | 100 MHz |
| DAC | LTC2686, 16-bit |
| ADC | NAFE73388, two configured 24-bit conversion channels |
| Programmable frequency range | 0.1 Hz–1 kHz |
| Minimum sweep increment | 0.1 Hz |
| DDS phase increment width | 48 bits |
| Nominal DAC sample-update rate | 100 kS/s |
| ADC nominal conversion rate | 36 kS/s (not sample-pair rate) |
| FFT lengths | 8, 16, 32, 64, 128, 256, 512, 1024 |
| Processor interface | Two 32-bit AXI4-Lite slave interfaces |
| Independent DAC/ADC SPI clock choices | 32, 24, 16, 10 and 8 MHz |

The full programmable frequency range is a design capability; the final hardware sweep documented here covers 1–100 Hz.

## RTL implementation

### 1. Excitation generation

- Frequency sweep controller with configurable start, stop, step and cycles per frequency.
- DDS-based sinusoidal generation with programmable amplitude and DAC voltage span.
- AXI4-Stream FIFO for clock-domain crossing between the generator and DAC SPI logic.
- Custom SPI logic for DAC initialization, sample transfer, load timing and manual register access.
- Final zero-output command at successful sweep completion.

For the 48-bit DDS at a 100 MHz phase clock, the phase increment is calculated as

```text
PINC = round(f_mHz × 2^48 / 100,000,000,000)
```

where frequency is represented in integer millihertz.

### 2. Acquisition and synchronization

- Independently configurable ADC SPI interface.
- ADC boot, configuration and register-readback verification.
- Sequential acquisition of reference (TCMD) and feedback conversion results.
- Timing-aware sample pairing and interpolation to obtain cycle-synchronized analysis frames.
- Dynamic FFT length selection based on excitation period and measured ADC sample-pair interval.

The two ADC channels are acquired sequentially; the design does not assume simultaneous analog sampling.

### 3. Adaptive FFT and V2.4 timing criterion

The acquisition controller chooses the largest feasible power-of-two analysis length based on the measured pair interval and excitation period.

Let **T** be the excitation period, **N** the FFT length and **M** the measured ADC pair interval plus a 3 µs guard interval. All timing quantities use the same clock-tick units.

For N ≥ 16, V2.4 uses:

```text
3T ≥ 8NM
```

This reduces the FFT length at approximately 75% of the previous changeover frequency, providing acquisition timing margin. At the minimum length N = 8, the original feasibility condition T ≥ 16M is retained.

The comparison is implemented in RTL using widened shift-and-add arithmetic and power-of-two shifts, without requiring general-purpose division for the changeover.

### 4. Frequency response computation

The FFT is applied to the reference and feedback frames sequentially using a shared FFT core. Complex spectral components at the selected reference bin are used to estimate the transfer function.

```text
H(f) = Feedback(f) / Reference(f)
Gain (dB) = 20 log10(|H(f)|)
Phase (degrees) = angle(H(f))
```

The PL performs fixed-point gain and phase calculations, accounts for configured PGA differences, and selects the highest-quality valid cycle result for each frequency point. Results are stored for PS readback; the best result is not a cycle average.

## PS–PL interface and C application

The PS uses memory-mapped AXI4-Lite transactions to configure the sweep, converter settings and data acquisition, then reads the computed results.

| Interface | Base address in the demonstrated block design |
|---|---|
| Acquisition / analysis | `0x43C00000` |
| Generation | `0x43C10000` |

![AXI address assignment](images/address_editor.png)

The [hardware-test application](software/FRA_Integrated_Hardware_Test.c) implements configuration, diagnostic readbacks, status polling, timeout handling and result retrieval.

Typical operation:

1. Verify acquisition IP identity and wait for DAC initialization.
2. Configure DAC SPI speed, range, amplitude and sweep parameters.
3. Set ADC SPI speed before ADC boot; check converter status and identity.
4. Set ADC input multiplexers and PGA configuration.
5. Enable ADC acquisition and wait for ADC and generation readiness.
6. Start the sweep and monitor completion and error status.
7. Stop ADC acquisition and read stored frequency, gain, phase, validity and quality.

The register bases must match the hardware platform when rebuilding the block design.

## Functional verification

The V2.4 design was verified in XSim using an integrated converter-model testbench and a dedicated adaptive-length boundary testbench. The boundary test verifies all FFT-length transitions and the minimum-length feasibility boundary.

The integrated test applies a nominal feedback amplitude ratio of 0.5 and a phase offset of −30°, testing 900 Hz and 1 kHz.

| Frequency | Expected gain | Simulated gain | Simulated phase | FFT length |
|---|---:|---:|---:|---:|
| 900 Hz | −6.021 dB | −6.007 dB | −29.959° | 8 |
| 1000 Hz | −6.021 dB | −5.965 dB | −30.789° | 8 |

![Integrated simulation results](results/Simulation.png)

## FPGA implementation

### Resource utilization

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| Slice LUTs | 15,815 | 53,200 | 29.73% |
| Slice registers | 20,767 | 106,400 | 19.52% |
| Block RAM tiles | 86.5 | 140 | 61.79% |
| DSP blocks | 66 | 220 | 30.00% |
| Occupied slices | 7,188 | 13,300 | 54.05% |

![Vivado resource utilization](images/utilization.png)

### Post-route timing

| Metric | Result |
|---|---:|
| Worst negative setup slack (WNS) | +0.269 ns |
| Total negative setup slack (TNS) | 0.000 ns |
| Worst hold slack (WHS) | +0.017 ns |
| Total negative hold slack (THS) | 0.000 ns |
| Worst pulse-width slack | +3.000 ns |
| Failing setup / hold / pulse-width endpoints | 0 / 0 / 0 |

The implemented design meets the specified timing constraints in the reported build. Positive slack is not a substitute for a complete clock-domain crossing and constraint audit.

![Vivado timing summary](images/Timing.png)

### Estimated power

| Metric | Vivado estimate |
|---|---:|
| Total on-chip power | 1.960 W |
| Dynamic power | 1.799 W |
| Device static power | 0.161 W |

These are post-implementation tool estimates (reported confidence: Low), not board-level power measurements.

[View power analysis](images/power.png) · [Implementation reports](reports/)

### Implemented device

![Placed and routed FPGA design](images/implemented_design%20%281%29.png)

## Hardware validation

The integrated V2.4 FRA was tested with a nominal 20 Hz low-pass filter on 22 December 2026.

| Parameter | Final test |
|---|---:|
| Start frequency | 1 Hz |
| Stop frequency | 100 Hz |
| Frequency step | 0.1 Hz |
| Total frequency points | 991 |
| Valid frequency records | **991** |
| Invalid frequency records | **0** |
| Frequency-record validity | **100%** |
| Approximate measured −3 dB crossing | 20.36 Hz |

### Improvement from V2.3 to V2.4

| Metric | V2.3 | V2.4 |
|---|---:|---:|
| Valid records | 978 | 991 |
| Invalid records | 13 | 0 |
| Validity | 98.69% | 100% |

### Selected measured values

| Frequency (Hz) | Gain (dB) | Phase (°) |
|---:|---:|---:|
| 1 | −0.012 | −2.733 |
| 10 | −0.957 | −25.203 |
| 20 | −2.935 | −42.492 |
| 50 | −8.391 | −63.103 |
| 100 | −13.778 | −69.688 |

[Download the measured frequency-response data](results/Data.txt).

The cutoff is estimated by interpolation between the measured magnitudes at 20.3 and 20.4 Hz. Complete frequency-record validity describes the tested sweep and is not a claim of 100% measurement accuracy. Full-range hardware validation and calibrated accuracy assessment are separate tasks.

## Repository structure

```text
.
├── rtl/          # Integrated Verilog RTL modules
├── ip/           # Vivado XCI IP configurations
├── constraints/  # XDC constraints
├── simulation/   # Verilog testbenches
├── software/     # PS-side C hardware-test application
├── reports/      # Vivado implementation reports
├── results/      # Measured data, Bode plot and simulation screenshot
├── images/       # Vivado design and implementation screenshots
└── README.md
```

## Recreating the design

This source-oriented repository is intended for inspection and reconstruction of the design, not a turnkey saved Vivado/SDK workspace.

1. Create a Vivado 2018.3 RTL project for the matching FPGA part.
2. Add the Verilog sources from `rtl/` as design sources and import the XCI configurations from `ip/`. Generate output products for each IP using compatible IP versions.
3. Add the testbenches from `simulation/` as simulation sources. Select the appropriate testbench top and run the behavioral simulation.
4. Package the integrated FRA RTL using `fra_integrated_top` as the IP top. Include its IP dependencies and expose both AXI4-Lite slave interfaces.
5. In a matching Zynq board-level project, add the packaged FRA IP, connect the PS AXI master, clock and reset, assign the address regions, and export the converter interfaces.
6. Apply the applicable XDC constraints to the correct hierarchy. Verify the target board's pin assignments, I/O standards, clock definitions and CDC constraints; avoid applying standalone and block-design clock definitions simultaneously.
7. Run synthesis and implementation, review timing, DRC and CDC reports, then generate the bitstream.
8. Export the hardware platform to SDK and create/build the PS application using the matching BSP and C source. Verify AXI base addresses and approved converter settings before connecting and operating the hardware.

The XCI files specify IP configuration, not the entire processing-system block design. Board presets, custom dependencies and matching Vivado/SDK platform settings may be necessary for a functional hardware rebuild.

## Acknowledgement

I sincerely thank **Shri Jathish J. K.**, my mentor at **VSSC–ISRO**, for his invaluable technical guidance and support throughout the internship.

**Nandan Dintakurthi**  
B.Tech Electronics and Communication Engineering, NIT Tiruchirappalli
