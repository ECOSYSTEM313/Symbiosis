"""EuroPi panel for the adjacent generated sym_control.py program."""
from utime import ticks_ms, ticks_diff, sleep_ms
from europi import ain, din, b1, b2, k1, k2, cv1, cv2, cv3, cv4, oled, turn_off_all_cvs
from sym_control import Program, TITLE, NAMES, START


class Panel:
    def __init__(self):
        self.program = Program()
        self.values = START[:]
        self.page = 0
        self.previous = [None, None]
        self.live = [False, False]
        self.edges = self.seen = 0
        self.show_page()

    def show_page(self):
        lines = [TITLE[:15]]
        for index in range(self.page, min(self.page + 2, len(NAMES))):
            lines.append("K%d %s" % (1 + (index % 2), NAMES[index][:12]))
        oled.centre_text("\n".join(lines))

    def rising(self):
        # The ISR records a short pulse. Display and control work stay in tick().
        self.edges = (self.edges + 1) & 255

    def change_page(self):
        if len(self.values) > 2:
            self.page = 2 - self.page
            self.previous = [None, None]
            self.live = [False, False]
            self.show_page()

    def scan(self):
        changed = False
        for i, knob in enumerate((k1, k2)):
            index = self.page + i
            if index >= len(self.values):
                break
            value = min(1.0, max(0.0, knob.percent(samples=4)))
            previous = self.previous[i]
            if previous is None:
                self.previous[i] = value
                continue
            if abs(previous - value) < 0.002:
                continue
            self.previous[i] = value
            delta = value - self.values[index]
            # Pick up the current setting before moving it, including after a page change.
            old_delta = previous - self.values[index]
            if min(abs(delta), abs(old_delta)) < 0.01 or old_delta * delta <= 0:
                self.live[i] = True
            if self.live[i] and abs(delta) > 0.001:
                self.values[index] = value
                changed = True
        if changed:
            self.program.panel(self.values)

    def tick(self, dt):
        edges = self.edges
        gate = bool(edges != self.seen or din.value() or b1.value())
        self.seen = edges
        x = self.program.step(dt, gate, ain.read_voltage(samples=4))
        cv1.voltage(5.0 * max(0.0, x))
        cv2.voltage(5.0 * max(0.0, -x))
        cv3.voltage(2.5 * (1.0 + x))
        cv4.value(x >= 0.5)


def main():
    turn_off_all_cvs()
    panel = Panel()
    last = scan = button = ticks_ms()
    pressed = b2.value()
    din.handler(panel.rising)
    try:
        while True:
            now = ticks_ms()
            delta = ticks_diff(now, last)
            if delta >= 2:
                last = now
                panel.tick(min(delta, 50) * 0.001)
            if ticks_diff(now, scan) >= 10:
                scan = now
                down = b2.value()
                if down and not pressed and ticks_diff(now, button) > 120:
                    button = now
                    panel.change_page()
                pressed = down
                panel.scan()
            sleep_ms(1)
    finally:
        din.reset_handler()
        turn_off_all_cvs()


if __name__ == "__main__":
    main()
