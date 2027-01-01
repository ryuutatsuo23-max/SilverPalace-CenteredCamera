"""Collect only wheel and lens measurements from new Survey 53 trace blocks."""
import argparse
import csv
from datetime import datetime
import math
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
FIELDS = ('tick game_s state room phase wheel arm first sensitivity collision seated '
          'door_progress photo_dx photo_dy photo_dz photo_pitch photo_fov').split()
HEADERS = {'T53'}
MODES = {'start', 'data', 'stop', 'single'}
COLUMNS = (
    'tick game_s state room phase wheel arm back side rise fov pitch yaw collision goal request lost '
    'lean_x lean_y shoulder first visibility marker sensitivity saved socket_height socket_side speed '
    'neck_forward head_forward clearance face_gate face_requested lean_z lead_goal door_progress '
    'height_setting height_request mounted_side head_shadow_path ride_scaled party_bridge eye_wait '
    'body_pending ride_transition deferred_framing shadow_only ride_arm ride_blend dismount_wait '
    'door_wait body_inset wide_indoor eye_repairs eye_bridges late_repairs seated seat_world target_z '
    'height_unavailable width_setting interaction aligned_holds room_returns seat_protected '
    'raised_test party_swaps landings seat_cursor target_x target_y seat_distance seat_height '
    'seat_side blend_proofs seat_edits smooth_returns standing_restores seat_writes pause_kind '
    'pause_fallbacks portrait_returns outdoor_restores pause_world seat_rising seat_early '
    'sprint_landings seat_auto prop_count quick_mounts prop_path prop_examined prop_close prop_small '
    'prop_sweeps prop_hits prop_grouped prop_instances paced_doors eye_carry eye_retry '
    'prop_containers prop_meshes prop_local_meshes prop_shared prop_singles scene_flag scene_owned '
    'door_equal door_early door_partial door_speed photo_dx photo_dy photo_dz photo_pitch photo_fov '
).split()


def parse_block(text, slot):
    lines = text.strip().splitlines()
    magic, number, t, mode, size = lines[0].split()
    seq, end = int(number), float(t)
    if (magic not in HEADERS or mode not in MODES or seq < 1 or seq % 8 != slot or
            not 1 <= int(size) <= 48 or len(lines) != int(size)+2 or lines[-1] != 'END '+number):
        raise ValueError("Incomplete trace block")
    columns = COLUMNS
    rows = []
    for line in lines[1:-1]:
        fields = line.split(',')
        if len(fields) != len(columns):
            raise ValueError("Unexpected trace format")
        row = dict(zip(columns, fields))
        for key, value in row.items():
            if key in ('state','room','phase','collision','visibility','face_gate'):
                if value and not (value.isascii() and (value.isalnum() or value == '?')):
                    raise ValueError("Invalid trace label")
            elif value and not (all(c in '-0123456789.' for c in value) and math.isfinite(float(value))):
                raise ValueError("Invalid measurement")
        tick, stamp = int(row['tick']), float(row['game_s'])
        if tick < 1 or not 0 <= stamp <= end or int(row['marker']) < 0:
            raise ValueError("Invalid tick")
        if rows and (tick != int(rows[-1]['tick'])+1 or stamp < float(rows[-1]['game_s'])):
            raise ValueError("Discontinuous trace")
        rows.append(row)
    if float(rows[-1]['game_s']) != end:
        raise ValueError("Missing final timestamp")
    return seq, mode, end, rows


def blocks(saved, since, seen):
    available = []
    for i in range(8):
        path = saved / f'DragoHorse_CameraTrace{i}.txt'
        try:
            s = path.stat()
            if s.st_mtime_ns <= max(since, seen.get(i, 0)) or not 0 < s.st_size <= 65536:
                continue
            if path.resolve() != path or path.is_symlink():
                continue
            data = path.read_bytes()
            if len(data) != s.st_size or path.stat().st_mtime_ns != s.st_mtime_ns:
                continue
            seq, mode, end, rows = parse_block(data.decode("utf-8-sig"), i)
            available.append((seq, mode, s.st_mtime_ns/1e9, end, rows))
            seen[i] = s.st_mtime_ns
        except (OSError, ValueError, IndexError):
            # A writer can truncate a slot before finishing it.
            continue
    return sorted(available)


def capture(saved, output, timeout):
    seen = {}
    since = time.time_ns()
    limit = deadline = time.monotonic() + timeout
    origin = previous = None
    print('Waiting for Detailed trace to turn on. Turn it off to finish.', flush=True)
    with output.open('x', encoding='utf-8', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=['session_s', *FIELDS], extrasaction='ignore')
        writer.writeheader()
        while time.monotonic() < deadline:
            for seq, mode, _, end, rows in blocks(saved, since, seen):
                if previous is None:
                    if mode not in ('start', 'data'):
                        continue
                    origin = float(rows[0]['game_s'])
                    print('Collecting local measurements.', flush=True)
                elif seq <= previous or mode == 'single':
                    continue
                elif mode == 'start' or end < origin:
                    return 'New session detected.'
                for row in rows:
                    row['session_s'] = round(float(row['game_s']) - origin, 6)
                    writer.writerow(row)
                stream.flush()
                previous = seq
                if mode == 'stop':
                    return 'Trace complete.'
                deadline = min(limit, time.monotonic() + 15)
            time.sleep(.06)
    return 'No further blocks. Turn off Detailed trace if it is still enabled.'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('saved', type=Path, help='SilverPalace Saved directory')
    args = parser.parse_args()
    saved = args.saved.resolve(strict=True)
    dest = ROOT / 'build'
    if not saved.is_dir() or dest.resolve() != dest or dest.is_symlink():
        parser.error('Check Saved and build paths')
    dest.mkdir(exist_ok=True)
    output = dest / datetime.now().strftime('trace-%Y%m%d-%H%M%S-%f.csv')
    if output.resolve() != output or output.is_symlink():
        parser.error('Unexpected trace path')
    print('Local output in build/', output.name, sep='', flush=True)
    try:
        print(capture(saved, output, 900))
    except KeyboardInterrupt:
        print('Capture stopped. Turn off Detailed trace in the game.')


if __name__ == '__main__':
    main()
