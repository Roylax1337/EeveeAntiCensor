"""Compile the actual staged render path in a temporary C harness."""
import subprocess
import sys
import tempfile
from pathlib import Path

tests = Path(__file__).resolve().parent
c = Path(sys.argv[1]) / 'Sources/EeveeSpotifyC'
host = (c / 'SpeedPitch/SpeedPitchEngine.m').read_text()
native = (c / 'EAC/EACNative.m').read_text()
render = native[native.index('bool EACReady('):native.index('static void install(')]
engine = host[host.index('static float sg_scratch['):host.index('// whether a buffer')]
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path / 'render.inc').write_text(render + engine)
    exe = path / 'test'
    subprocess.run(['cc', '-std=c11', '-O2', '-fsanitize=address,undefined',
                    '-I', tmp, '-I', c / 'EAC', tests / 'render.c', c / 'EAC/EACSync.c',
                    '-lm', '-o', exe], check=True)
    subprocess.run([exe], check=True)
