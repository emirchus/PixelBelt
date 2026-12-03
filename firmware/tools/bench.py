import sys, time, glob, serial

PORT = glob.glob('/dev/cu.usbmodem*')


def open_port(timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        ports = glob.glob('/dev/cu.usbmodem*')
        if ports:
            try:
                return serial.Serial(ports[0], 115200, timeout=0.3)
            except Exception:
                pass
        time.sleep(0.2)
    raise SystemExit('no port')


def ask(s, cmd, endtok, timeout=30):
    s.reset_input_buffer()
    s.write(cmd.encode())
    out, end = [], time.time() + timeout
    while time.time() < end:
        l = s.readline().decode(errors='replace').strip()
        if l.startswith('B '):
            out.append(l[2:])
            if endtok in l:
                break
    return out


def boot_marks(s):
    # Pide las marcas hasta que la placa responda (acaba de arrancar).
    end = time.time() + 15
    while time.time() < end:
        out = ask(s, 'P', 'heap=', 1.5)
        if out and 'heap=' in out[-1]:
            return out
    return ['no response']


def main():
    mode = sys.argv[1]
    s = open_port()
    if mode == 'seed':
        print('\n'.join(ask(s, 'I', 'seeded image', 20)))
        print('\n'.join(ask(s, 'G', 'seeded gif', 30)))
    elif mode == 'img':  # deja la imagen como estado guardado (arranque en modo imagen)
        print('\n'.join(ask(s, 'I', 'seeded image', 20)))
    elif mode == 'run':
        print('\n'.join(ask(s, 'M', 'done', 60)))
    elif mode == 'boot':
        n = int(sys.argv[2]) if len(sys.argv) > 2 else 3
        for i in range(n):
            s.write(b'R')
            s.flush()
            s.close()
            time.sleep(1.5)
            s = open_port()
            print(f'--- boot {i}')
            print('\n'.join(boot_marks(s)))


if __name__ == '__main__':
    main()
