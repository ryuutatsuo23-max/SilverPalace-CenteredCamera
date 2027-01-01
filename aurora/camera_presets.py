"""Build camera presets from the pinned, uncompressed Unlocked Angles mod.

No game installation or loader is needed. This deliberately accepts one version
of the published mod. All changes are fixed size and confined to named states.
"""
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from io import BytesIO
from pathlib import Path
import struct
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
from blake3 import blake3

RELEASE = HERE.parent / 'build/SilverPalace-CensorToggle-Unlocked-Angles-Aurora-v0.3.0.zip'
DIGEST = 'edcead66629c3e010c1c38e681203e5246630cf3786fd22f6ccd4d746b8c729e'
STEM = 'pakchunk0-CameraUnlock-WindowsClient_99_P'
FOOT = ('EP_EXPLORE_VELOCITY_STATE', 'EP_EXPLORE_SPEED_MODIFY')
INDOOR = 'EP_EXPLORE_INDOOR'
HORSE = ('EP_VEHICLE_EXPLORE_VELOCITY_STATE', 'EP_VEHICLE_EXPLORE_SPEED_MODIFY_STATE',
         'EP_VEHICLE_FLY_VELOCITY_STATE', 'EP_VEHICLE_EXPLORE_FLY_SPEED_MODIFY_STATE',
         'EP_VEHICLE_EXPLORE_FLY_SPECIAL_MOVEMENT')
SPRINT = ['ECameraSpecialMovementTypes::CSMT_Vehicle_Fly_Sprint' + s for s in ('Start', 'Loop')]
YAW = 'ESocketOffsetControlMode::YawPitch'
MOTION = 'ESocketOffsetControlMode::MovementAndViewRot'


def check(ok, reason):
    if not ok:
        raise ValueError(reason)


def published():
    check(RELEASE.is_file() and RELEASE.resolve() == RELEASE, 'Unexpected source')
    data = RELEASE.read_bytes()
    check(sha256(data).hexdigest() == DIGEST, 'Unknown Unlocked Angles release')
    with ZipFile(BytesIO(data)) as archive:
        return {name: archive.read(name) for name in archive.namelist()}


def u(data, i, size=4, order='little'):
    return int.from_bytes(data[i:i+size], order)


def chunks(toc, cas, refresh=False):
    # This V7 IoStore has no compression or partitions. The TOC has one
    # 33-byte metadata record per chunk with a 20-byte content digest.
    check(len(toc) == 5419 and len(cas) in (6970151, 6970263) and toc[16] == 7
          and struct.unpack_from('<6I', toc, 20) == (144, 31, 129, 12, 0, 32)
          and u(toc, 44) == 65536 and u(toc, 80) == 8, 'Unexpected container')
    pos = 0
    for i in range(31):
        entry = 144 + 31*12 + i*10
        start = u(toc, entry, 5, 'big')
        size = u(toc, entry+5, 5, 'big')
        if i in (3, 9):
            growth = 56 if len(cas) == 6970263 else 0
            check(size == {3: 172224, 9: 172246}[i] + growth, 'Unexpected vehicle package')
        check(start % 65536 == 0 and size > 0, 'Invalid chunk')
        for cursor in range(0, size, 65536):
            block = 144 + 31*22 + (start+cursor)//65536*12
            length = min(65536, size-cursor)
            check(u(toc, block, 5) == pos+cursor and u(toc, block+5, 3) == length
                  and u(toc, block+8, 4) == length, 'Non-contiguous or compressed block')
        at = len(toc) - (31-i)*33
        digest = blake3(cas[pos:pos+size]).digest(20)
        if refresh:
            toc[at:at+20] = digest
        check(toc[at:at+20] == digest, f'Invalid chunk {i}')
        yield i, pos, size
        pos += size
    check(pos == len(cas), 'Unaccounted bytes')


@dataclass(frozen=True)
class Tag:
    name: str
    types: tuple
    start: int
    end: int

    def span(self):
        return slice(self.start, self.end)


class Asset:
    """Parse tagged properties in the known EntryPointConfig data assets."""
    def __init__(self, data, start, size):
        self.data = data
        self.end = start + size
        a = start + 92
        count, total = struct.unpack_from('<II', data, a)
        check(100 < count < 400 and total < size, 'Unexpected names')
        header = a + 16 + 8*count
        lengths = struct.unpack_from(f'>{count}H', data, header)
        check(sum(lengths) == total, 'Name table mismatch')
        self.names = []
        p = header+2*count
        for n in lengths:
            self.names.append(data[p:p+n].decode('ascii'))
            p += n
        # A rebuilt mount includes the appended exploration enum. Accept
        # both formats so the lab can validate the public release again.
        extra = self.names[-1] == 'EModifyCameraStateAvailableEPID::VELOCITY_EXPLORE'
        self.label = self.names[-3 if extra else -2]
        if extra:
            check(self.label.endswith(('VehicleHorse','VehicleRaceHorse')), 'Unexpected appended name')
        check(self.label.startswith('DA_EntryPointConfig_'), 'Unknown asset')
        self.start = start+u(data, start+4)
        check(p <= self.start < self.end, 'Package header')

    def name(self, at):
        ident = u(self.data, at, 8)
        check(ident < len(self.names), f'Unexpected name at {at}')
        return self.names[ident]

    def tag(self, at):
        name = self.name(at)
        at += 8
        if name == 'None':
            return Tag(name, (), at, at)
        types, todo = [], 1
        while todo:
            check(len(types) < 10, 'Invalid type tree')
            types.append(self.name(at))
            todo += u(self.data, at+8)-1
            at += 12
        size, flags = u(self.data, at), self.data[at+4]
        check(flags in (0, 8, 16) and at+5+size <= self.end, f'Unexpected tag {name}')
        return Tag(name, tuple(types), at+5, at+5+size)

    def fields(self, tag, skip=0):
        at = tag.start+skip
        result = {}
        while at < tag.end:
            item = self.tag(at)
            if item.name == 'None':
                check(item.end == tag.end, 'Unexpected struct tail')
                return result
            check(item.name not in result and item.end <= tag.end, f'Invalid field {item.name}')
            result[item.name] = item
            at = item.end
        raise ValueError(f'Unterminated {tag.name}')

    def states(self, names=None):
        if names is None:
            names = HORSE if self.label.endswith(('VehicleHorse', 'VehicleRaceHorse')) else FOOT
        result = {}
        for state in names:
            needle = struct.pack('<Q', self.names.index(state))
            pos = self.start
            while (at := self.data.find(needle, pos, self.end)) >= 0:
                pos = at+8
                # EPID is an FName in SP_EntryPointID followed immediately
                # by EPConfig_V2. Ignore references to this state elsewhere.
                if at < self.start+74 or u(self.data, at-74, 8) != self.names.index('EPID'):
                    continue
                tag = self.tag(at-74)
                ident = self.fields(tag)['ID']
                config = self.tag(tag.end)
                check(tag.types[:2] == ('StructProperty', 'SP_EntryPointID')
                      and ident.start == at and self.name(at) == state
                      and config.name == 'EPConfig_V2' and config.types[1] == 'InstancedStruct'
                      and u(self.data, config.start+4) == config.end-config.start-8
                      and state not in result, 'Unrecognized camera entry')
                fields = self.fields(config, 8)
                if state == HORSE[-1]:
                    moves = fields['StateConfigMap']
                    check(u(self.data, moves.start) == 4, 'Unexpected movement rows')
                    group = self.tag(moves.start+4)
                    check(group.name == 'TypeGroup' and group.end-group.start == 20
                          and u(self.data, group.start) == 2
                          and [self.name(group.start+n) for n in (4, 12)] == SPRINT, 'Not sprint start/loop')
                    camera = self.tag(group.end)
                    check(camera.name == 'StateConfig' and camera.types[1] == 'SPExploreCameraStateConfig'
                          and camera.end < moves.end, 'Missing sprint camera')
                    fields = self.fields(camera)
                result[state] = fields
        check(tuple(result) == names, f'Incomplete state set in {self.label}')
        return result


def assets(toc, cas):
    # The container header, system, battle templates and generic state
    # tables are left byte-for-byte identical to the angles release.
    for i, start, size in chunks(toc, cas):
        if i not in (2, 5, 6, 14, 19, 27):
            yield Asset(cas, start, size)


def unpack(data, tag, fmt):
    check(tag.end-tag.start == struct.calcsize('<'+fmt), f'Bad size for {tag.name}')
    return struct.unpack_from('<'+fmt, data, tag.start)


def set_value(data, tag, payload):
    check(tag.end-tag.start == len(payload), f'Cannot resize {tag.name}')
    data[tag.span()] = payload


def boolean(data, tag, enabled):
    check(tag.types == ('BoolProperty',) and tag.start == tag.end
          and data[tag.start-1] in (0, 16), f'Invalid boolean {tag.name}')
    data[tag.start-1] = 16 if enabled else 0


def clear_map(data, tag):
    # UE serialized map = removal count, keys, addition count, pairs.
    # Replace a single (0, curve) binding with removals for the normalized
    # endpoints. This leaves an empty map with no null curve and no resizing.
    check(tag.types == ('MapProperty', 'FloatProperty', 'ObjectProperty'), 'Unexpected curve map')
    if data[tag.span()] == bytes(8):
        return
    removed, added, key, curve = unpack(data, tag, 'IIfi')
    check((removed, added, key) == (0, 1, 0) and curve < 0, 'Unknown curve association')
    set_value(data, tag, struct.pack('<IffI', 2, 0, 1, 0))


def center(asset, dest, shot, zoom):
    offset = shot['SocketOffset']
    x, y, z = unpack(dest, offset, 'ddd')
    check(x == 0 and abs(y) <= 150 and abs(z) < 100, 'Unknown socket')
    set_value(dest, offset, struct.pack('<ddd', x, 0, z))
    clear_map(dest, shot['SocketOffsetModifyCurves'])
    curve = shot['SocketOffsetModifyCurve']
    check(curve.types == ('ObjectProperty',) and unpack(dest, curve, 'i')[0] <= 0, 'Unknown curve')
    set_value(dest, curve, bytes(4))
    mode = shot['SocketControlMode']
    check(asset.name(mode.start) in (YAW, MOTION), 'Unexpected socket mode')
    set_value(dest, mode, struct.pack('<Q', asset.names.index(YAW)))
    boolean(dest, shot['bEnableHorizontalLag'], False)
    if zoom:
        clear_map(dest, shot['ArmLengthModifyCurves'])


def edit_asset(asset, dest, zoom):
    original = asset.data
    states = asset.states()
    for name, state in states.items():
        riding = name in HORSE
        cfg = asset.fields(state['ZoomCfg'])
        far = state['DefaultCamera']
        frames = (cfg['CloseCamera'], cfg['MidCamera'], far)
        if name == HORSE[-1]:
            shot = asset.fields(far)
            check(unpack(original, shot['SpringLength'], 'f') == (330,)
                  and unpack(original, shot['DefaultFOV'], 'f') == (115,)
                  and unpack(original, shot['SocketOffset'], 'ddd') == (0, 120, 20),
                  'Sprint signature changed')
        if zoom:
            # The dormant flying speed and sprint slots are 40-unit placeholders
            # with no rider pivot. Use that state's real shot at all distances.
            if name in HORSE[3:]:
                for tag in frames[:2]:
                    check(unpack(original, asset.fields(tag)['SpringLength'], 'f') == (40,)
                          and tag.types == far.types, 'Unexpected flight defaults')
                    set_value(dest, tag, original[far.span()])
            if riding:
                # The references must come from this same horse package.
                ground = asset.fields(states[HORSE[0]]['ZoomCfg'])
                check(asset.name(ground['ZoomTag'].start) == 'Horse'
                      and unpack(original, ground['ZoomCurve'], 'i')[0] < 0, 'No horse zoom curve')
                for key in ('ZoomCurve', 'ZoomTag', 'ZoomTagName', 'ZoomInterpSpeed', 'ZoomStep'):
                    set_value(dest, cfg[key], original[ground[key].span()])
            boolean(dest, cfg['bZoomEnabled'], True)
            set_value(dest, cfg['ZoomMidValue'], struct.pack('<f', 0.5))
        side = asset.fields(state['SocketYCollisionOffsetCfg'])
        boolean(dest, side['bEnableSocketYOffset'], False)
        distances = (200, 400, 800) if riding else (150, 320, 800)
        for tag, length in zip(frames, distances, strict=True):
            check(tag.types[:2] == ('StructProperty', 'CameraBasicConfig'), 'Unknown camera shot')
            shot = asset.fields(tag)
            center(asset, dest, shot, zoom)
            if zoom:
                set_value(dest, shot['SpringLength'], struct.pack('<f', length))
    return len(states)


def variant(files, *, zoom):
    toc, cas = files[STEM+'.utoc'], files[STEM+'.ucas']
    check(sha256(toc).hexdigest() == '199e32ce8a1ab8855c50693837825c24ba151fcdcf1722668f5ce4b8d9b952bd'
          and sha256(cas).hexdigest() == '4d18a2c1a29b01fd7a5415fc1cc800a6de8935683c9f3a505d648b4b1a63005c',
          'Unexpected camera mod version')
    index, result = bytearray(toc), bytearray(cas)
    totals = Counter(edit_asset(asset, result, zoom) for asset in assets(toc, cas))
    check(totals == {2: 23, 5: 2}, 'Missing camera presets')
    list(chunks(index, result, refresh=True))
    return {STEM+'.utoc': bytes(index), STEM+'.ucas': bytes(result)}


TOC, CAS = STEM + '.utoc', STEM + '.ucas'


def mounted(stock, centered):
    # Apply the indoor changes from the signed-off centered package to the
    # wider zoom presets. Stop if both edits would touch the same byte.
    ground = variant(stock, zoom=False)
    wide = variant(stock, zoom=True)
    data, toc = bytearray(wide[CAS]), bytearray(wide[TOC])
    for i, (before, after) in enumerate(zip(ground[CAS], centered[CAS], strict=True)):
        if before != after:
            check(data[i] == before, 'Zoom and indoor edits overlap')
            data[i] = after
    for asset in assets(wide[TOC], wide[CAS]):
        for key, state in asset.states().items():
            if key not in HORSE:
                continue
            zoom = asset.fields(state['ZoomCfg'])
            close, mid = (asset.fields(zoom[k]) for k in ('CloseCamera', 'MidCamera'))
            check(unpack(data, mid['SpringLength'], 'f') == (400,)
                  and unpack(data, close['SpringLength'], 'f') == (200,), 'Horse ladder')
            for field in ('SpringLength', 'DefaultFOV', 'SocketOffset'):
                set_value(data, mid[field], wide[CAS][close[field].span()])
    list(chunks(toc, data, refresh=True))
    return {TOC: bytes(toc), CAS: bytes(data)}


def walking(old):
    # The speed entry blends a second complete third-person camera over
    # VELOCITY_EXPLORE. Both contain the same zoom geometry in the base configuration.
    # Bypass only this optional speed blend, never the wheel or collision.
    data, toc = bytearray(old[CAS]), bytearray(old[TOC])
    for asset in assets(old[TOC], old[CAS]):
        states = asset.states()
        if FOOT[1] not in states:
            continue
        base, speed = (states[k] for k in FOOT)
        ep = asset.fields(base['StateModifyCfg'])['EPType']
        switch = speed['bEnableSpeedModify']
        check(asset.name(ep.start) == 'EModifyCameraStateAvailableEPID::VELOCITY_EXPLORE'
                and asset.name(speed['eTransferRule'].start) == 'E_EntryPointTransferRule::EPTR_Blendable'
                and data[switch.start-1] == 16, 'Unexpected outdoor blend')
        boolean(data, switch, False)
    list(chunks(toc, data, refresh=True))
    return {TOC: bytes(toc), CAS: bytes(data)}


def close_up(old):
    # Walking selected the middle shot even after a stationary close-up.
    # Match the framing at both stops without touching collision or lag.
    data, toc = bytearray(old[CAS]), bytearray(old[TOC])
    for asset in assets(old[TOC], old[CAS]):
        for key, state in asset.states().items():
            if key not in FOOT:
                continue
            zoom = asset.fields(state['ZoomCfg'])
            close, mid = (asset.fields(zoom[k]) for k in ('CloseCamera', 'MidCamera'))
            check(unpack(data, close['SpringLength'], 'f') == (150,)
                    and unpack(data, mid['SpringLength'], 'f') == (320,)
                    and unpack(data, close['DefaultFOV'], 'f') == (60,), 'Unexpected outdoor framing')
            for shot in (close, mid):
                set_value(data, shot['SpringLength'], struct.pack('<f', 100))
            for name in ('DefaultFOV', 'ActorOffset', 'SocketOffset'):
                set_value(data, mid[name], old[CAS][close[name].span()])
    list(chunks(toc, data, refresh=True))
    return {TOC: bytes(toc), CAS: bytes(data)}


def indoors(old):
    # The same opt-in exploration override can now reach a room. Keep each
    # Interior zoom group, activation rule, transition, wall probe and shot.
    data, toc = bytearray(old[CAS]), bytearray(old[TOC])
    changed = set()
    for asset in assets(old[TOC], old[CAS]):
        if asset.label.endswith(('VehicleHorse', 'VehicleRaceHorse')):
            continue
        states = asset.states((INDOOR, FOOT[0]))
        room, foot = states[INDOOR], states[FOOT[0]]
        dst, src = (asset.fields(s['StateModifyCfg'])['EPType'] for s in (room, foot))
        check(dst.types == src.types == ('EnumProperty', 'EModifyCameraStateAvailableEPID',
                                           '/Script/SPGameFramework', 'ByteProperty')
                and asset.name(dst.start) == 'EModifyCameraStateAvailableEPID::ECS_NONE'
                and asset.name(src.start) == 'EModifyCameraStateAvailableEPID::VELOCITY_EXPLORE'
                and asset.name(room['ActivationFlag'].start) == 'ECameraContextSwitchFlag::ECSF_IN_INDOOR'
                and asset.name(asset.fields(room['ZoomCfg'])['ZoomTag'].start) == 'Interior',
                'Unexpected indoor camera configuration')
        set_value(data, dst, old[CAS][src.span()])
        changed.add(asset.label)
    check(len(changed) == 23, 'Incomplete indoor set')
    list(chunks(toc, data, refresh=True))
    return {TOC: bytes(toc), CAS: bytes(data)}


def exploration(old):
    """Disable the native close-zoom takeover in these two presets only."""
    data, toc = bytearray(old[CAS]), bytearray(old[TOC])
    changed = set()
    for asset in assets(old[TOC], old[CAS]):
        if asset.label.endswith(('VehicleHorse', 'VehicleRaceHorse')):
            continue
        states = asset.states((FOOT[0], INDOOR))
        for key in (FOOT[0], INDOOR):
            entry = asset.fields(states[key]['ObserveCfg'])['bObserveEnabled']
            check(data[entry.start-1] == 16, 'Unexpected Observe flag')
            boolean(data, entry, False)
            changed.add((asset.label, key))
    check(len(changed) == 46, 'Incomplete Observe coverage')
    list(chunks(toc, data, refresh=True))
    return {TOC: bytes(toc), CAS: bytes(data)}


def mount_routes(old):
    # Both horse packages lack the exploration enum. Copy its serialized
    # name and hash from the same container. Keep all existing name indices,
    # virtual block boundaries and cooked source offsets. Only two route
    # fields change per export. Photo mode and strafe stay game-controlled.
    toc, cas = bytearray(old[TOC]), old[CAS]
    name = 'EModifyCameraStateAvailableEPID::VELOCITY_EXPLORE'
    entries = list(chunks(toc,cas))
    source = Asset(cas,*entries[0][1:])
    i = source.names.index(name)
    name_hash = cas[108+8*i:116+8*i]
    result = bytearray()
    for index,start,size in entries:
        pkg = bytearray(cas[start:start+size])
        if index in (3,9):
            asset = Asset(cas,start,size)
            count,total = struct.unpack_from('<II',pkg,92)
            check(count==247 and asset.label.endswith(('VehicleHorse','VehicleRaceHorse'))
                    and name not in asset.names and pkg[100:108]==cas[100:108], 'Vehicle names')
            states = asset.states()
            for key in (HORSE[0],HORSE[2]):
                ep=asset.fields(states[key]['StateModifyCfg'])['EPType']
                check(ep.types[1]=='EModifyCameraStateAvailableEPID' and ep.end-ep.start==8
                        and asset.name(ep.start)=='EModifyCameraStateAvailableEPID::ECS_NONE','Vehicle route')
                struct.pack_into('<Q',pkg,ep.start-start,count)
            hashes=108+8*count
            strings=hashes+2*count
            end=strings+total
            check(pkg[end:end+23]==bytes([7])+bytes(22) and u(pkg,24)==end+23,'Bulk map alignment')
            # 8 byte hash + 2 byte header + 49 ANSI bytes. Alignment
            # padding shrinks from seven to four. Bulk data map stays empty.
            pkg=(pkg[:hashes]+name_hash+pkg[hashes:strings]+struct.pack('>H',len(name))+
                 pkg[strings:end]+name.encode('ascii')+bytes([4])+bytes(19)+pkg[end+23:])
            check(len(pkg)==size+56,'Vehicle header size')
            struct.pack_into('<II',pkg,92,count+1,total+len(name))
            for off in (4,24,28,32,36,40,44,48):
                struct.pack_into('<I',pkg,off,u(pkg,off)+56)
        # Rebase physical offsets and final short block sizes. The
        # uncompressed packages still occupy the same logical blocks.
        entry=144+31*12+index*10
        block0=u(toc,entry,5,'big')//65536
        check((len(pkg)-1)//65536==(size-1)//65536,'Block count')
        toc[entry+5:entry+10]=len(pkg).to_bytes(5,'big')
        for cursor in range(0,len(pkg),65536):
            block=144+31*22+(block0+cursor//65536)*12
            length=min(65536,len(pkg)-cursor)
            toc[block:block+12]=((len(result)+cursor).to_bytes(5,'little')+
                                  length.to_bytes(3,'little')+length.to_bytes(4,'little'))
        result.extend(pkg)
    list(chunks(toc,result,refresh=True))
    return {TOC:bytes(toc),CAS:bytes(result)}


def presets(centered):
    result = indoors(close_up(walking(mounted(published(), centered))))
    for name, digest in (
        (TOC, 'f7b4dae6771fe51a52a4a7d953eb607bf99df357a5574d45ecf9acc59a5088fd'),
        (CAS, 'cc7e499e8d0d6449aac71a191bd10b70da0b23911bf5bff1787127270aba3131'),
    ):
        check(sha256(result[name]).hexdigest() == digest, 'Unexpected base camera data ' + name)
    result = mount_routes(exploration(result))
    for name, digest in (
        (TOC, 'b2bbfd3284b287d3db270e7fb38e26740771e5da2afb63ea662820c1e91d4936'),
        (CAS, '6781c0c559ee4003305fd1bd12c6cdebe8c25b3b0697acf53245a03348fa8b6b'),
    ):
        check(sha256(result[name]).hexdigest() == digest, 'Unexpected camera data ' + name)
    return result
