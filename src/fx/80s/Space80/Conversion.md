# Wet-output converter study

[Glass Nave 80](GlassNave.md) · [Zig implementation and tests](converter.zig) · [Return to 80s FX](../README.md)

The feedback network operates at the host rate. The converter processes the wet pickup only. Set **COLOR** to 100 to hear the full path, or zero to compare against the uncolored return. The three paths run continuously so a profile change can crossfade without flushing the tank. The crossfade time constant is 4 ms.

| CONVERTER | Acquisition | Reconstruction |
| --- | --- | --- |
| Studio | Host rate | Smooth peak rounding and a single low pass capped at 12.8 kHz |
| Float 12 | Up to 25.6 kHz, five gain ranges | Held sample and fourth-order low pass capped at 8.8 kHz |
| SAR 16 | Up to 33.85 kHz, ideal settled comparator | Held sample and fourth-order low pass capped at 12 kHz |

Clock rates and filter settings are independent design choices. Each clock is capped at the host rate. The two clocked paths also filter before acquisition. Each fourth-order response uses two state-variable sections with Q values of 0.5411961 and 1.306563. Their cutoffs are further limited to 39% of the host rate.

## Signal path

The input to all three branches is $u=x/\sqrt{1+0.36 x^2}$. The clock phase advances by $r=\min(1,F_c/F_s)$. After a crossing, subtract one and use the remaining phase $p$ to interpolate the acquisition instant between adjacent filtered samples.

$$v_n=u_n+(u_{n-1}-u_n)p/r$$

In Float 12, each channel independently chooses a gain $G\in\{1,2,4,8,16\}$. Increase gain below 0.44 of current full scale and reduce it above 0.98. The gap avoids oscillation at a boundary. A signed 12-bit mantissa gives a local step of $1/(2048G)$. The SAR path rounds to the nearest signed 16-bit code and saturates at the rails. A reference loop checks all 65,536 code intervals against successive comparator decisions.

An isolated probe at a host rate of 96 kHz checks each clocked path using a sine of peak amplitude 0.1. The 500 Hz RMS value must fall between 0.066 and 0.073. At 22 kHz it must remain below 0.004. The undriven channel must stay silent. The probe exercises alias rejection at one frequency. Full converter sweeps, settling errors and calibration against measured devices remain open.
