<#
.SYNOPSIS
    Composes the background music for the demo video from pure maths: no samples, loops or recordings.
    Every sound is a sine wave or filtered noise generated below, so there is no third-party copyright in it.
.EXAMPLE
    .\New-DemoMusic.ps1 -Path music.wav -Seconds 170
#>
param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][double]$Seconds)

Add-Type -TypeDefinition @'
using System;
using System.IO;
public static class DemoMusic {
    const int Rate = 44100;
    static double Hz(int midi) { return 440.0 * Math.Pow(2, (midi - 69) / 12.0); }

    static void Add(float[] l, float[] r, double start, double length, double hz, double gain, double pan, double attack, double decay, bool pluck) {
        int from = (int)(start * Rate), count = (int)(length * Rate);
        for (int i = 0; i < count && from + i < l.Length; i++) {
            double t = i / (double)Rate;
            double env = Math.Min(1, t / attack) * (pluck ? Math.Exp(-t / decay) : 1) * Math.Min(1, (length - t) / 0.25);
            double p = 2 * Math.PI * hz * t;
            double s = pluck ? Math.Sin(p) + 0.35 * Math.Sin(2 * p) * Math.Exp(-t * 6) + 0.12 * Math.Sin(3 * p) * Math.Exp(-t * 9)
                             : Math.Sin(p) + 0.5 * Math.Sin(p * 1.003) + 0.25 * Math.Sin(2 * p) * (0.6 + 0.4 * Math.Sin(t * 1.3));
            s *= env * gain;
            l[from + i] += (float)(s * (1 - pan)); r[from + i] += (float)(s * pan);
        }
    }

    public static void Write(string path, double seconds) {
        int n = (int)(seconds * Rate);
        float[] l = new float[n], r = new float[n];
        Random rng = new Random(2026);
        double beat = 60.0 / 84, bar = beat * 4;
        int[][] chords = { new[]{50,57,60,64,65}, new[]{46,53,57,60,65}, new[]{53,60,64,67,69}, new[]{48,55,59,62,67},
                           new[]{50,57,60,64,69}, new[]{46,53,58,62,65}, new[]{43,50,58,62,65}, new[]{45,52,55,61,64} };
        int[][] patterns = { new[]{1,3,4,2,3,4,1,3}, new[]{4,2,3,1,4,3,2,3}, new[]{1,2,3,4,3,2,4,3} };
        int bars = (int)Math.Ceiling(seconds / bar);
        for (int b = 0; b < bars; b++) {
            int[] c = chords[b % chords.Length];
            double at = b * bar;
            bool full = b >= 4 && b < bars - 4;
            for (int k = 1; k < 5; k++) Add(l, r, at, bar + 0.3, Hz(c[k]), 0.028, 0.3 + 0.1 * k, 0.7, 1, false);
            Add(l, r, at, beat * 2.8, Hz(c[0] - 12), 0.13, 0.5, 0.02, 1.4, true);
            int[] pat = patterns[(b / 4) % patterns.Length];
            for (int e = 0; e < 8; e++) {
                if (!full && e % 2 == 1) continue;
                double human = rng.NextDouble() * 0.012, vel = 0.055 + 0.02 * rng.NextDouble() + (e == 0 ? 0.015 : 0);
                double hz = Hz(c[pat[e]] + 12), when = at + e * beat / 2 + human, pan = e % 2 == 0 ? 0.35 : 0.65;
                Add(l, r, when, 1.4, hz, vel, pan, 0.004, 0.45, true);
                Add(l, r, when + beat * 0.75, 1.2, hz, vel * 0.3, 1 - pan, 0.004, 0.4, true);
            }
            if (!full) continue;
            for (int q = 0; q < 4; q++) {
                int from = (int)((at + q * beat) * Rate);
                if (q % 2 == 0) for (int i = 0; i < Rate / 4 && from + i < n; i++) {
                    double t = i / (double)Rate; float s = (float)(0.2 * Math.Exp(-t * 16) * Math.Sin(2 * Math.PI * (48 * t + 3.2 * (1 - Math.Exp(-t * 28)))));
                    l[from + i] += s; r[from + i] += s;
                }
                int hat = from + (int)(beat / 2 * Rate); double last = 0;
                for (int i = 0; i < Rate / 12 && hat + i < n; i++) {
                    double w = rng.NextDouble() * 2 - 1, s = (w - last) * 0.012 * Math.Exp(-i / (Rate * 0.015)); last = w;
                    l[hat + i] += (float)(s * 0.8); r[hat + i] += (float)s;
                }
            }
        }
        double peak = 0; for (int i = 0; i < n; i++) peak = Math.Max(peak, Math.Max(Math.Abs(l[i]), Math.Abs(r[i])));
        using (BinaryWriter w = new BinaryWriter(File.Create(path))) {
            w.Write("RIFF".ToCharArray()); w.Write(36 + n * 4); w.Write("WAVEfmt ".ToCharArray()); w.Write(16); w.Write((short)1); w.Write((short)2);
            w.Write(Rate); w.Write(Rate * 4); w.Write((short)4); w.Write((short)16); w.Write("data".ToCharArray()); w.Write(n * 4);
            for (int i = 0; i < n; i++) {
                double t = i / (double)Rate, fade = Math.Min(1, t / 2) * Math.Min(1, (seconds - t) / 5) * 0.6 / peak * 32767;
                w.Write((short)(l[i] * fade)); w.Write((short)(r[i] * fade));
            }
        }
    }
}
'@
[DemoMusic]::Write([IO.Path]::GetFullPath($Path), $Seconds)
