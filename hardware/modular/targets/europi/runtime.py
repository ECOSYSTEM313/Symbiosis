# Small mono control kernel. Time is the measured interval in seconds.
from math import atan2, cos, floor, sin, sqrt

BPM = 120.0
TAU = 6.283185307179586


def _nearest(x):
    return -floor(0.5 - x) if x < 0 else floor(x + 0.5)


def _fade(ms, dt):
    return 1.0 - 2.0 ** max(-60.0, -9965.8 * dt / max(ms, 0.05))


def _swing(phase, pairs, amount):
    n = _nearest(max(1.0, min(16.0, pairs)))
    p = (phase % 1.0) * n
    x = p % 1.0
    split = 0.5 + 0.45 * max(-1.0, min(1.0, amount))
    bent = 0.5 * x / split if x < split else 0.5 + 0.5 * (x - split) / (1 - split)
    return (floor(p) + bent) / n


def _stutter(phase, slices, repeats, reverse):
    n = _nearest(max(1.0, min(32.0, slices)))
    times = _nearest(max(1.0, min(16.0, repeats)))
    p = (phase * n % 1.0) * times
    return 1.0 - (p % 1.0) if reverse >= 0.5 and floor(p) % 2 else p % 1.0


def _polar(x, y, turn, output):
    which = _nearest(output)
    if which <= 0:
        return x * cos(TAU * turn) - y * sin(TAU * turn)
    if which == 1:
        return y * cos(TAU * turn) + x * sin(TAU * turn)
    if which == 2:
        return sqrt(x * x + y * y)
    return (atan2(y, x) / TAU + turn) % 1.0 if x or y else 0.0


class _Delay:
    def __init__(self):
        self.data = bytearray(2001)
        self.head = 0

    def tick(self, dt, gate, ms):
        # Fill skipped milliseconds with the last sampled gate.
        previous = self.data[self.head]
        for _ in range(min(50, max(1, _nearest(1000 * dt)))):
            self.head = (self.head + 1) % len(self.data)
            self.data[self.head] = previous
        self.data[self.head] = int(gate >= 0.5)
        delay = _nearest(min(2000.0, max(0.0, ms)))
        return float(self.data[self.head - delay])


class _Cell:
    def __init__(self, index):
        self.value = 0.0
        self.high = False
        self.up = False
        self.index = -1
        self.known = 0
        self.seed = ((0x9E3779B9 ^ (index * 2 * 0x85EBCA6B)) | 1) & 0xFFFFFFFF

    def edge(self, gate):
        rise = not self.high and gate > 0.5
        self.high = gate > 0.5
        return rise

    def ramp(self, dt, rate, reset):
        phase = 0.0 if self.edge(reset) else self.value
        self.value = (phase + rate * dt) % 1.0
        return phase

    def beat(self, dt, length):
        phase = self.value
        self.value = (phase + (BPM / 60.0) * dt / max(0.01, length)) % 1.0
        return phase

    def lfo(self, dt, rate, offset):
        phase = self.value
        self.value = (phase + rate * dt) % 1.0
        return sin((phase + offset) * TAU)

    def noise(self):
        x = self.seed
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= x >> 17
        x ^= (x << 5) & 0xFFFFFFFF
        self.seed = x
        return (x if x < 0x80000000 else x - 0x100000000) / 2147483648.0

    def random(self, dt, gate):
        if self.edge(gate):
            self.value = self.noise()
        return self.value

    def hold(self, dt, x, gate):
        if self.edge(gate):
            self.value = x
        return self.value

    def slew(self, dt, x, ms):
        self.value += (x - self.value) * _fade(ms, dt)
        return self.value

    def follow(self, dt, x, ms):
        x = abs(x)
        # The Lab follower rises by 5% per sample at 48 kHz.
        amount = 1.0 - 0.95 ** (48000 * dt) if x > self.value else _fade(ms * 3, dt)
        self.value += (x - self.value) * amount
        return self.value

    def slope(self, dt, gate, rise, fall, loop):
        if self.edge(gate):
            self.up = True
        if self.up:
            self.value += 1000 * dt / max(0.05, rise)
        else:
            self.value -= 1000 * dt / max(0.05, fall)
        if self.value >= 1.0:
            self.value, self.up = 1.0, False
        elif self.value <= 0.0:
            self.value, self.up = 0.0, loop > 0.5
        return self.value

    def decay(self, dt, gate, ms):
        value = 1.0 if self.edge(gate) else self.value
        self.value = 0.0 if value < 1e-6 else value * (1.0 - _fade(ms, dt))
        return value

    def steps(self, dt, gate, a, b, c, d):
        if self.edge(gate):
            self.index = (self.index + 1) % 16
            digits = (a, b, c, d)[self.index // 4]
            divisor = (1000, 100, 10, 1)[self.index % 4]
            n = _nearest(max(0, min(9999, digits))) // divisor % 10
            self.value = 0.0 if n == 0 else 0.7 if n == 1 else 1.0
        return self.value if self.high else 0.0

    def riff(self, dt, gate, length, change):
        if self.edge(gate):
            self.index = (self.index + 1) % int(min(16, max(1, length)))
            if (self.noise() + 1.0) * 0.5 < change or self.index >= self.known:
                self.row[self.index] = self.noise()
            self.known = max(self.known, self.index + 1)
            self.value = self.row[self.index]
        return self.value

    def shiftreg(self, dt, x, gate, tap, feedback, reverse):
        if self.edge(gate):
            start, end, step = (0, 7, 1) if reverse >= 0.5 else (7, 0, -1)
            value = x + (self.row[start] - x) * max(0.0, min(1.0, feedback))
            for i in range(start, end, step):
                self.row[i] = self.row[i + step]
            self.row[end] = value
        return self.row[_nearest(max(1, min(8, tap))) - 1]

    def drift(self, dt, hz):
        if not self.known:
            self.a, self.b = self.noise(), self.noise()
            self.known = 1
        phase = self.value
        x = self.a + (self.b - self.a) * phase * phase * (3.0 - 2.0 * phase)
        self.value += min(1.0, max(0.0, hz * dt))
        if self.value >= 1:
            self.value -= 1.0
            self.a, self.b = self.b, self.noise()
        return x

    def chaos(self, dt, hz):
        if not self.known:
            self.x, self.y, self.z = 3.0 + self.noise(), 5.0, 20.0
            self.known = 1
        # Bounded Lorenz update. The mono jack carries the Lab's left lane.
        t = min(0.01, max(0.0, 0.75 * hz * dt))
        u = self.x + 10.0 * (self.y - self.x) * t
        v = self.y + (u * (28.0 - self.z) - self.y) * t
        w = self.z + (u * v - (8.0 / 3.0) * self.z) * t
        self.x = max(-50.0, min(50.0, u))
        self.y = max(-50.0, min(50.0, v))
        self.z = max(0.0, min(80.0, w))
        return max(-1.0, min(1.0, self.x * 0.05))

    def burst(self, dt, gate, count, gap, width):
        tick = dt * 1000.0
        if self.edge(gate):
            self.known = _nearest(max(1.0, min(32.0, count)))
            self.period = max(2 * tick, gap)
            self.width = max(tick, min(self.period - tick, width))
            self.value = 0.0
        if not self.known:
            return 0.0
        output = float(self.value < self.width)
        self.value += tick
        if self.value >= self.period:
            self.known -= 1
            self.value %= self.period
        return output

