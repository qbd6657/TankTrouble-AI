import argparse
import struct
import subprocess
import zlib
from pathlib import Path


def decode_movie(raw):
    body = zlib.decompress(raw[8:]) if raw[:3] == b'CWS' else raw[8:]
    header_size = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    return body[:header_size], body[header_size:]


def encode_movie(version, body):
    return b'CWS' + bytes([version]) + struct.pack('<I', 8 + len(body)) + zlib.compress(body)


def tag_bytes(code, data):
    if len(data) < 63:
        return struct.pack('<H', (code << 6) | len(data)) + data
    return struct.pack('<HI', (code << 6) | 63, len(data)) + data


def read_tags(data):
    offset = 0
    while offset < len(data):
        start = offset
        desc, = struct.unpack_from('<H', data, offset)
        offset += 2
        size = desc & 63
        if size == 63:
            size, = struct.unpack_from('<I', data, offset)
            offset += 4
        end = offset + size
        if end > len(data):
            raise ValueError('Incomplete SWF tag')
        yield desc >> 6, data[offset:end], data[start:end]
        offset = end


def insert_actions(data, source_actions, root, sprite_action=3):
    result = []
    frame = 1
    targets = {1: 0, 7: 1, 53: 2} if root else {1: sprite_action}
    inserted = set()
    sprites = {272: 3}
    if len(source_actions) == 5:
        sprites[237] = 4
    for code, payload, serialized in read_tags(data):
        if code == 39 and root:
            character = int.from_bytes(payload[:2], 'little')
            if character in sprites:
                nested = insert_actions(payload[4:], source_actions, False, sprites[character])
                result.append(tag_bytes(39, payload[:4] + nested))
                inserted.add(character)
                continue
        if code == 1 and frame in targets:
            result.append(tag_bytes(12, source_actions[targets[frame]]))
            inserted.add(frame)
        if code == 1:
            frame += 1
        result.append(serialized)
    assert inserted == (set(targets) | set(sprites) if root else set(targets)), inserted
    return b''.join(result)


def insert_initial_controller(tags, initial_actions):
    initial_id = struct.pack('<H', 413)
    base_id = struct.pack('<H', 272)
    if any(payload.startswith(initial_id) for _, payload, _ in read_tags(tags)):
        raise ValueError('Initial controller sprite ID is already in use')
    result = []
    inserted = False
    for code, payload, raw in read_tags(tags):
        result.append(raw)
        if code == 39 and payload.startswith(base_id):
            # Reuse the native Laika sprite and append the frozen 初代 override.
            frames = insert_actions(payload[4:], [initial_actions], False, 0)
            result.append(tag_bytes(39, initial_id + payload[2:4] + frames))
            result.append(tag_bytes(56, struct.pack('<H', 1) + initial_id + b'tankTroubleAIInitial\0'))
            inserted = True
    if not inserted:
        raise ValueError('Native controller sprite is missing')
    return b''.join(result)


def main():
    parser = argparse.ArgumentParser()
    for option in ('java', 'ffdec', 'input', 'output', 'work'):
        parser.add_argument('--' + option, type=Path, required=True)
    args = parser.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    original = args.input.read_bytes()
    header, tags = decode_movie(original)
    empty_actions = b'\x96\x07\x00\x00dummy\x00\x17\x00'
    source_directory = Path(__file__).parent
    models = source_directory.parent.parent / '模型-Models' / '25Hz'
    current = models / '一代-Gen1'
    initial = models / '初代-Original'
    frozen = initial / 'controller.avm1'
    # One source of truth per module. Never silently fall back to old copies.
    common = ('controller', 'maneuvers', 'laser', 'arsenal', 'relocation')
    bundles = [
        [source_directory / 'menu.as', source_directory / 'archive.as'],
        [source_directory / 'join.as'],
        [source_directory / 'battle.as', current / 'arsenal-world.as', current / 'tactics.as',
         source_directory / 'replay.as', source_directory / 'sync25.as'],
        [current / (name + '.as') for name in common + ('model-bridge', 'duel', 'position', 'planning')],
        [current / 'remote.as'],
    ]
    # A source checkout can build without the frozen controller binary.
    if not frozen.exists():
        bundles.append([initial / (name + '.as') for name in common])
    if header[-4:-2] != struct.pack('<H', 25 * 256):
        raise ValueError('Expected a 25 Hz base movie')
    template = args.work / 'template.swf'
    template.write_bytes(encode_movie(original[3], header[:-2] + struct.pack('<H', len(bundles)) +
                                      (tag_bytes(12, empty_actions) + tag_bytes(1, b'')) * len(bundles) +
                                      tag_bytes(0, b'')))
    sources = args.work / 'scripts'
    for frame, bundle in enumerate(bundles, 1):
        target = sources / f'frame_{frame}' / 'DoAction.as'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b'\n'.join(path.read_bytes() for path in bundle))
    compiled = args.work / 'compiled.swf'
    subprocess.run([str(args.java), '-Djava.awt.headless=true', '-jar', str(args.ffdec),
                    '-onerror', 'abort', '-importScript', str(template), str(compiled), str(sources)], check=True)
    _, compiled_tags = decode_movie(compiled.read_bytes())
    actions = [data for code, data, _ in read_tags(compiled_tags) if code == 12]
    assert len(actions) == len(bundles) and all(len(data) > len(empty_actions) for data in actions)
    initial_actions = frozen.read_bytes() if frozen.exists() else actions[5]
    required = (b'botInterceptTime', b'botLaneOrder', b'botCratePickup', b'botPositionGuard', b'botReleaseTurn')
    if not all(name in actions[3] for name in required) or b'setInputToDoActions' not in initial_actions:
        raise ValueError('Incomplete AI controller')
    tags = insert_initial_controller(tags, initial_actions)
    result = encode_movie(original[3], header + insert_actions(tags, actions[:5], True))
    (current / 'controller.avm1').write_bytes(actions[3])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    tmp = args.output.with_suffix('.swf.tmp')
    tmp.write_bytes(result)
    tmp.replace(args.output)
    print(f'Added {sum(map(len, actions))} bytes of compiled ActionScript to the 4399 movie.')


if __name__ == '__main__':
    main()

