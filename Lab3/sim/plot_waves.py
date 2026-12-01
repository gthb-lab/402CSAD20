"""Рендер осцилограм I2C з VCD (Icarus Verilog)."""
import sys, os
from vcdvcd import VCDVCD
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

VCD = sys.argv[1] if len(sys.argv) > 1 else "tb_i2c.vcd"
OUT = sys.argv[2] if len(sys.argv) > 2 else "../img"
NO_TITLE = os.environ.get("NO_TITLE") == "1"
os.makedirs(OUT, exist_ok=True)
v = VCDVCD(VCD)
FS = float(v.timescale["factor"])

BG, GRID, WAVE, BUS, TXT, MARK, ANN = "#eceff4", "#d8dee9", "#5e81ac", "#4c8a3e", "#2e3440", "#bf616a", "#8f5c8a"
TX_ST = ["IDLE", "START", "ADDR", "AACK", "DATA", "DACK", "STOP", "?"]
RX_ST = ["IDLE", "START", "ADDR", "AACK", "DATA", "MNACK", "STOP", "?"]


def tv(name):
    return [(t * FS * 1e6, val) for t, val in v[name].tv]


def at(name, t_us):
    last = None
    for t, val in tv(name):
        if t > t_us:
            break
        last = val
    return last


def fmt(val, kind):
    if val is None or any(c in val for c in "xXzZ"):
        return "X"
    n = int(val, 2)
    if kind == "bus8":
        return f"{n:02X}"
    if kind == "bus7":
        return f"{n:02X}"
    if kind == "txst":
        return TX_ST[n]
    if kind == "rxst":
        return RX_ST[n]
    return str(n)


def rising(name, t0=0, t1=1e18):
    out, prev = [], None
    for t, val in tv(name):
        if prev in ("0",) and val == "1" and t0 <= t <= t1:
            out.append(t)
        prev = val
    return out


def plot(signals, t0, t1, fname, title, markers=(), ann=None):
    n = len(signals)
    fig, ax = plt.subplots(figsize=(14, 0.6 * n + 1.2), dpi=130)
    fig.patch.set_facecolor(BG)
    ax.set_facecolor(BG)
    for i, (label, name, kind) in enumerate(signals):
        y = n - 1 - i
        seg = [(t0, at(name, t0))] + [(t, val) for t, val in tv(name) if t0 < t <= t1]
        seg.append((t1, seg[-1][1]))
        if kind == "bit":
            xs, ys = [], []
            for (ta, va), (tb, _) in zip(seg[:-1], seg[1:]):
                lvl = 0.75 if va == "1" else (0.05 if va == "0" else 0.4)
                xs += [ta, tb]
                ys += [y + lvl, y + lvl]
            ax.fill_between(xs, y + 0.05, ys, color=WAVE, alpha=0.15, lw=0)
            ax.plot(xs, ys, color=WAVE, lw=1.3)
        else:
            for (ta, va), (tb, _) in zip(seg[:-1], seg[1:]):
                if tb <= ta:
                    continue
                d = min((tb - ta) * 0.15, (t1 - t0) * 0.004)
                ax.plot([ta, ta + d, tb - d, tb, tb - d, ta + d, ta],
                        [y + .4, y + .75, y + .75, y + .4, y + .05, y + .05, y + .4], color=BUS, lw=1.1)
                txt = fmt(va, kind)
                if (tb - ta) > (t1 - t0) * 0.022 * max(1, len(txt) / 2.5):
                    ax.text((ta + tb) / 2, y + .4, txt, color=TXT, fontsize=7.5,
                            ha="center", va="center", family="monospace")
        ax.text(t0 - (t1 - t0) * 0.005, y + .4, label, color=TXT, fontsize=9,
                ha="right", va="center", family="DejaVu Sans Mono", fontweight="bold")
        ax.axhline(y - 0.12, color="#ffffff", lw=2.0)
    for (tm, lab) in markers:
        ax.axvline(tm, color=MARK, lw=1.1, ls="--")
        if lab:
            ax.text(tm, n + 0.05, lab, color=MARK, fontsize=8, ha="center", va="bottom")
    if ann:
        row, items = ann
        for tc, lab in items:
            ax.text(tc, n - 1 - row + 0.4, lab, color=ANN, fontsize=7.5, ha="center", va="center",
                    fontweight="bold")
    ax.set_xlim(t0, t1)
    ax.set_ylim(-0.3, n + 0.6)
    ax.set_yticks([])
    ax.tick_params(colors=TXT, labelsize=8)
    for s in ax.spines.values():
        s.set_color("#4c566a")
    ax.set_xlabel("Час, мкс", color=TXT, fontsize=9)
    ax.grid(axis="x", color="#ffffff", lw=1.2)
    if not NO_TITLE:
        ax.set_title(title, color=TXT, fontsize=11, loc="left")
    plt.subplots_adjust(left=0.13, right=0.99, top=0.95 if NO_TITLE else 0.9,
                        bottom=0.12 if n > 6 else 0.2)
    fig.savefig(f"{OUT}/{fname}", facecolor=BG)
    plt.close(fig)
    print("saved", fname)


def bit_labels(t_start, t_stop, names):
    """Підписи бітів над SDA: по одному на кожен фронт SCL між START і STOP."""
    rises = rising("tb_i2c.scl", t_start, t_stop)
    items = [(t_start, "S")]
    for t, nm in zip(rises, names):
        items.append((t + 0.6, nm))
    items.append((t_stop, "P"))
    return items


def bits(byte, n=8, prefix="D"):
    return [f"{prefix}{i}={(byte >> i) & 1}" if False else str((byte >> i) & 1) for i in range(n - 1, -1, -1)]


wr_starts = rising("tb_i2c.wr_start")
rd_starts = rising("tb_i2c.rd_start")
busy_falls = [t for t, val in tv("tb_i2c.busy") if val == "0" and t > 1]
t_end = tv("tb_i2c.busy")[-1][0] + 10

# 1. Загальний вигляд
plot([("addr", "tb_i2c.addr[6:0]", "bus7"), ("wr_start", "tb_i2c.wr_start", "bit"),
      ("wr_data", "tb_i2c.wr_data[7:0]", "bus8"), ("rd_start", "tb_i2c.rd_start", "bit"),
      ("busy", "tb_i2c.busy", "bit"), ("SCL", "tb_i2c.scl", "bit"), ("SDA", "tb_i2c.sda", "bit"),
      ("wr_done", "tb_i2c.wr_done", "bit"), ("rd_valid", "tb_i2c.rd_valid", "bit"),
      ("rd_data", "tb_i2c.rd_data[7:0]", "bus8"), ("nack", "tb_i2c.nack", "bit")],
     0, t_end, "01_overview.png",
     "Рис. 1. Загальний вигляд: 2 записи (0x4D), 2 читання (0x4D), запис і читання за відсутньою адресою 0x12")

# 2. Дільник частоти
tq = [t for t in rising("tb_i2c.dut.qtick") if t > 20][0]
plot([("clk", "tb_i2c.clk", "bit"), ("clkgen.cnt", "tb_i2c.dut.u_clk.cnt[4:0]", "int"),
      ("qtick", "tb_i2c.dut.qtick", "bit")],
     tq - 0.35, tq + 0.35, "02_clk_divider.png",
     "Рис. 2. CLK 24 МГц і дільник: qtick кожні 30 тактів (1,25 мкс) = 4 x 200 кГц")

# 3. Запис 0x9A за адресою 0x4D
t0 = wr_starts[0]
t1 = [t for t in busy_falls if t > t0][0]
names = [str((0x4D >> i) & 1) for i in range(6, -1, -1)] + ["W", "ACK"] + \
        [str((0x9A >> i) & 1) for i in range(7, -1, -1)] + ["ACK"]
plot([("SCL", "tb_i2c.scl", "bit"), ("SDA", "tb_i2c.sda", "bit"),
      ("tx.state", "tb_i2c.dut.u_tx.state[2:0]", "txst"), ("tx.bit_idx", "tb_i2c.dut.u_tx.bit_idx[2:0]", "int"),
      ("tx.shreg", "tb_i2c.dut.u_tx.shreg[7:0]", "bus8"), ("tx.sda_oe", "tb_i2c.dut.tx_sda_oe", "bit"),
      ("slave s_oe", "tb_i2c.s_oe", "bit"), ("slave s_mem", "tb_i2c.s_mem[7:0]", "bus8"),
      ("wr_done", "tb_i2c.wr_done", "bit")],
     t0 - 2.5, t1 + 2.5, "03_write_9A.png",
     "Рис. 3. Запис 0x9A за адресою 0x4D: S, 1001101, W, ACK, 10011010, ACK, P",
     ann=(1, bit_labels(t0 + 2.5, t1 - 2.5, names)))

# 4. Читання 0xC5 з адреси 0x4D (друге читання)
t0 = rd_starts[1]
t1 = [t for t in busy_falls if t > t0][0]
names = [str((0x4D >> i) & 1) for i in range(6, -1, -1)] + ["R", "ACK"] + \
        [str((0xC5 >> i) & 1) for i in range(7, -1, -1)] + ["NACK"]
plot([("SCL", "tb_i2c.scl", "bit"), ("SDA", "tb_i2c.sda", "bit"),
      ("rx.state", "tb_i2c.dut.u_rx.state[2:0]", "rxst"), ("rx.bit_idx", "tb_i2c.dut.u_rx.bit_idx[2:0]", "int"),
      ("rx.shreg", "tb_i2c.dut.u_rx.shreg[7:0]", "bus8"), ("rx.sda_oe", "tb_i2c.dut.rx_sda_oe", "bit"),
      ("slave s_oe", "tb_i2c.s_oe", "bit"), ("rd_valid", "tb_i2c.rd_valid", "bit"),
      ("rd_data", "tb_i2c.rd_data[7:0]", "bus8")],
     t0 - 1.2, t1 + 2.5, "04_read_C5.png",
     "Рис. 4. Читання з адреси 0x4D: S, 1001101, R, ACK, 11000101 (0xC5 від Slave), NACK, P",
     ann=(1, bit_labels(t0 + 2.5, t1 - 2.5, names)))

# 5. NACK: запис за відсутньою адресою 0x12
t0 = wr_starts[2]
t1 = [t for t in busy_falls if t > t0][0]
names = [str((0x12 >> i) & 1) for i in range(6, -1, -1)] + ["W", "NACK"]
plot([("SCL", "tb_i2c.scl", "bit"), ("SDA", "tb_i2c.sda", "bit"),
      ("tx.state", "tb_i2c.dut.u_tx.state[2:0]", "txst"), ("slave s_oe", "tb_i2c.s_oe", "bit"),
      ("wr_done", "tb_i2c.wr_done", "bit"), ("nack", "tb_i2c.nack", "bit")],
     t0 - 2.5, t1 + 2.5, "05_nack.png",
     "Рис. 5. Запис за відсутньою адресою 0x12: Slave не тягне SDA на 9-му такті -> NACK, одразу STOP",
     ann=(1, bit_labels(t0 + 2.5, t1 - 2.5, names)))
