# Reproduce byte a byte lo que manda la app (paleta + índices) e inyecta los paquetes por serial
# en la placa con firmware -e bench. Comprueba acks, tamaños en flash y sumas. Uso: upload_test.py
import random, struct, sys, time
from bench import open_port, ask, boot_marks

random.seed(1)
MTU = 185
IMG_PAYLOAD = min(max(MTU - 3, 20), 182) - 4
GIF_PAYLOAD = min(max(MTU - 3, 20), 182) - 3
W, H, GW, GH, N = 320, 170, 160, 85, 12


def csum(b):
    return sum(x * (i % 251 + 1) for i, x in enumerate(b)) & 0xFFFFFFFF


acks = []


def lines(s, until, timeout):
    """Lee líneas 'B ...' hasta que una cumpla until(l); las 'B ack' van a la cola."""
    end = time.time() + timeout
    while time.time() < end:
        l = s.readline().decode(errors='replace').strip()
        if l.startswith('B ack '):
            acks.append(l[6:])
        if l.startswith('B ') and until(l):
            return l
    raise SystemExit('timeout')


def inject(s, kind, data):
    s.write(b'U' + kind + struct.pack('<H', len(data)) + data)
    s.flush()
    lines(s, lambda l: l == 'B k', 5)


def wait_ack(s, want, timeout=8):
    end = time.time() + timeout
    while time.time() < end:
        if acks:
            a = acks.pop(0)
            if a == want:
                return
            raise SystemExit(f'ack inesperado {a!r}, esperaba {want!r}')
        try:
            lines(s, lambda l: l.startswith('B ack '), 0.5)
        except SystemExit:
            pass
    raise SystemExit(f'timeout esperando ack {want!r}')


def status(s):
    return ask(s, 'S', 'status', 10)[-1]


def send_gif(s, pal, frames):
    inject(s, b'g', bytes([1]) + struct.pack('<H', N) + b''.join(struct.pack('<H', 100) for _ in range(N)))
    wait_ack(s, 'begin')

    def frame(data, idx, ack):
        for off in range(0, len(data), GIF_PAYLOAD):
            inject(s, b'g', bytes([2]) + struct.pack('<H', off) + data[off:off + GIF_PAYLOAD])
        inject(s, b'g', bytes([3, idx & 0xFF, idx >> 8]))
        wait_ack(s, ack)

    frame(pal, 0xFFFF, 'pal')
    for i, f in enumerate(frames):
        frame(f, i, f'f{i}')
    inject(s, b'g', bytes([4]))
    wait_ack(s, 'ok', 20)


def send_img(s, packed):
    for off in range(0, len(packed), IMG_PAYLOAD):
        inject(s, b'i', struct.pack('<I', off) + packed[off:off + IMG_PAYLOAD])
    inject(s, b'c', b'{"c":"img_show"}')


s = open_port()
s.reset_input_buffer()
pal = bytes(random.randrange(256) for _ in range(512))
frames = [bytes(random.randrange(256) for _ in range(GW * GH)) for _ in range(N)]
img = pal + bytes(random.randrange(256) for _ in range(W * H))

t = time.time(); send_gif(s, pal, frames); print(f'gif ok en {time.time() - t:.1f} s (incluye el serial)')
st = status(s); print(st)
exp = 2 + 2 * N + 512 + N * GW * GH
assert f'anim_size={exp}' in st and 'mode=4' in st and f'gif_count={N}' in st, 'GIF mal guardado'

t = time.time(); send_img(s, img); time.sleep(2.5); print(f'imagen enviada en {time.time() - t:.1f} s')
st = status(s); print(st)
assert f'img_ram={csum(img)}' in st and f'img_file={csum(img)}' in st and f'img_file_size={len(img)}' in st and 'mode=3' in st, 'imagen mal guardada'

s.write(b'R'); s.flush(); s.close(); time.sleep(1.5)
s = open_port(); boot_marks(s)
st = status(s); print('tras reiniciar:', st)
assert f'img_ram={csum(img)}' in st and 'mode=3' in st, 'imagen no sobrevivió al reinicio'
print('OK')
