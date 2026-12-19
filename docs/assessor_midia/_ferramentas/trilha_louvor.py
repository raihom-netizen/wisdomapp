"""🎹 Trilha instrumental de louvor, ORIGINAL (gerada aqui, sem direitos de terceiros).

    python trilha_louvor.py <saida.wav> <segundos>
Piano suave + pad de cordas, progressão I–V–vi–IV em Ré maior, 72 bpm, com entrada e saída suaves.
"""
import sys, wave
import numpy as np

SR = 44100


def nota(m):  # número MIDI → Hz
    return 440.0 * 2 ** ((m - 69) / 12)


def piano(f, dur):
    t = np.arange(int(SR * dur)) / SR
    env = np.exp(-t * 2.2) * (1 - np.exp(-t * 300))
    s = sum(a * np.sin(2 * np.pi * f * k * t) for k, a in [(1, 1), (2, .45), (3, .18), (4, .08)])
    return s * env


def pad(fs, dur):
    t = np.arange(int(SR * dur)) / SR
    env = np.minimum(1, t / 1.2) * np.minimum(1, (dur - t) / 1.2).clip(0)
    s = 0
    for f in fs:
        for d in (-0.15, 0, 0.15):  # leve desafinação = corpo de cordas
            s = s + np.sin(2 * np.pi * (f + d) * t + np.sin(2 * np.pi * 0.2 * t))
    return s * env / (len(fs) * 3)


def gerar(saida, segundos):
    beat = 60 / 72; compasso = 4 * beat
    # D, A, Bm, G (tríades + baixo)
    acordes = [(50, [62, 66, 69]), (45, [61, 64, 69]), (47, [62, 66, 71]), (43, [62, 67, 71])]
    n = int(SR * (segundos + 3)); mix = np.zeros(n)
    t = 0.0; i = 0
    padrao = [0, 1, 2, 1, 0, 1, 2, 1]  # arpejo em colcheias
    while t < segundos:
        baixo, tri = acordes[i % 4]
        ini = int(t * SR)
        p = pad([nota(m - 12) for m in tri] + [nota(baixo)], compasso + 1.0) * 0.55
        mix[ini:ini + len(p)] += p[:n - ini]
        for j, idx in enumerate(padrao):
            k = ini + int(j * beat / 2 * SR)
            if k >= n: break
            q = piano(nota(tri[idx] + (12 if j == 4 else 0)), 2.5) * 0.32
            mix[k:k + len(q)] += q[:n - k]
        b = piano(nota(baixo), 3.5) * 0.35
        mix[ini:ini + len(b)] += b[:n - ini]
        t += compasso; i += 1
    mix = mix[:int(SR * segundos)]
    # eco suave (sala)
    for atraso, g in ((0.11, .25), (0.23, .15), (0.37, .08)):
        d = int(atraso * SR); mix[d:] += mix[:-d] * g
    f = np.ones_like(mix); fi = int(SR * 2); fo = int(SR * 3)
    f[:fi] = np.linspace(0, 1, fi); f[-fo:] = np.linspace(1, 0, fo)
    mix = mix * f; mix = mix / np.abs(mix).max() * 0.8
    pcm = (mix * 32767).astype(np.int16)
    with wave.open(saida, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())


if __name__ == '__main__':
    gerar(sys.argv[1], float(sys.argv[2]))
