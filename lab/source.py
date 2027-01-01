"""Assemble the Survey 53 Lua modules, preserving navigation's local scope."""
from pathlib import Path
import re
from lupa.lua54 import LuaRuntime

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SRC = HERE / 'src'
INCLUDE = re.compile(r'^return require\("(Camera\w+)"\)\n', re.M)


def check(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    check(path.resolve() == path and path.is_relative_to(ROOT), f'Unexpected source {path}')
    return path.read_text(encoding='utf-8')


def assemble():
    seen = set()

    def include(match):
        name = match[1]
        check(name not in seen, 'Duplicate camera module ' + name)
        seen.add(name)
        return read(SRC / (name + '.lua')).rstrip() + '\n'

    script = INCLUDE.sub(include, read(SRC / 'Navigation.lua'))
    check(seen and seen == {p.stem for p in SRC.glob('Camera*.lua')}, 'Check the module list')
    check(script.count('require("DragoHorse_CensorNav_v2")') == 1, 'Expected one navigation dependency')
    LuaRuntime().compile(script, name='Camera+ Survey 53')
    return script.encode()


if __name__ == '__main__':
    from hashlib import sha256
    print('Survey 53 Lua SHA-256', sha256(assemble()).hexdigest())
