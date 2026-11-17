"""One-time migration of recovered board evidence to Inspector-editable resources.

Run from the project root. Subsequent layout edits belong in resources/layout;
rerunning this explicitly overwrites those assets from the historical evidence.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REF = ROOT / 'original_board/references'
OUT = ROOT / 'resources/layout'

def read(name):
    return json.loads((REF / (name + '.json')).read_text())

def val(value):
    if isinstance(value, bool): return 'true' if value else 'false'
    if isinstance(value, str): return json.dumps(value, ensure_ascii=False)
    if isinstance(value, (int, float)): return repr(value)
    if isinstance(value, list): return '[' + ', '.join(map(val, value)) + ']'
    if isinstance(value, dict): return '{' + ', '.join(val(k)+': '+val(v) for k,v in value.items()) + '}'
    raise TypeError(value)

def vec(v): return 'Vector3(' + ', '.join(map(repr, v)) + ')'
def mat(m): return 'Transform3D(' + ', '.join([repr(m[r][c]) for r in range(3) for c in range(3)] + [repr(m[r][3]) for r in range(3)]) + ')'
def bounds(center, size): return 'AABB(' + ', '.join(map(repr, [c-s/2 for c,s in zip(center,size)] + size)) + ')'
def points(a): return 'PackedVector3Array(' + ', '.join(repr(x) for p in a for x in p) + ')'
def pos(t): return [t[k] for k in ('x', 'y', 'z')]
def camera_mat(t):
    x,y,z,w = [t['m_LocalRotation'][k] for k in ('x','y','z','w')]
    n = (x*x+y*y+z*z+w*w)**.5
    x,y,z,w = [v/n for v in (x,y,z,w)]
    b = [[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]]
    sign = [1,1,-1]
    p = pos(t['m_LocalPosition']); s=pos(t['m_LocalScale'])
    return [[b[r][c]*sign[r]*sign[c]*s[c] for c in range(3)] + [p[r]*sign[r]] for r in range(3)]

def write_layout():
    zones = read('phone_board_layout_runtime')['rows']
    interaction = read('phone_interaction_runtime')
    visual = read('phone_actor_visual_bounds')['profiles']
    ext = ['board_layout', 'board_zone', 'board_bounds', 'board_mana_layout']
    sections = []
    zone_ids = []
    for i,(name,row) in enumerate(zones.items()):
        if name not in ['Zone_Friendly_Play','Zone_Opposing_Play','Zone_Friendly_Hero','Zone_Opposing_Hero','Zone_Friendly_HeroPower','Zone_Opposing_HeroPower','Zone_Friendly_Deck','Zone_Opposing_Deck','EndTurnButton']: continue
        sid='Zone_'+str(i);zone_ids.append(sid)
        props=['script = ExtResource("2")','zone_name = &'+val(name),'pose = '+mat(interaction['end_turn']['world_matrix'] if name=='EndTurnButton' else row['phone_world_matrix'])]
        if 'collider_bounds' in row:
            box=row['collider_bounds'];m=row['phone_world_matrix']
            # Recovered play-zone matrices are axis-aligned; store geometry locally.
            assert all(m[r][c] == 0 for r in range(3) for c in range(3) if r != c)
            center=[(box['center'][r]-m[r][3])/m[r][r] for r in range(3)]
            size=[box['size'][r]/abs(m[r][r]) for r in range(3)]
            props.append('local_bounds = '+bounds(center,size))
        if 'spacing' in row:
            props.extend(['max_slots = '+str(row['spacing']['max_slots']),'width_modifiers = PackedFloat64Array('+', '.join(map(repr,row['spacing']['phone_width_modifiers']))+')'])
        if 'phone_card_target_scale' in row:
            relative_scale=[row['phone_card_target_scale'][r]/abs(row['phone_world_matrix'][r][r]) for r in range(3)]
            props.append('card_scale = '+vec(relative_scale))
        sections.append('[sub_resource type="Resource" id="'+sid+'"]\n'+'\n'.join(props))
    profile_maps=[]
    for kind, profiles in [('collider',interaction['colliders']),('visual',visual)]:
        profile_map={}
        for i,(name,boxes) in enumerate(profiles.items()):
            ids=[]
            for j,box in enumerate(boxes):
                sid=f'{kind}_{i}_{j}';ids.append('SubResource('+val(sid)+')')
                m=box['relative_matrix'] if kind=='collider' else box['actor_relative_matrix']
                center=box['local_center'] if kind=='collider' else box['mesh_local_bounds']['center']
                size=box['local_size'] if kind=='collider' else box['mesh_local_bounds']['size']
                props=['script = ExtResource("3")','relative_pose = '+mat(m),'bounds = '+bounds(center,size)]
                if kind=='collider':props+=['enabled = '+val(box['serialized_enabled']),'trigger = '+val(box['is_trigger'])]
                sections.append('[sub_resource type="Resource" id="'+sid+'"]\n'+'\n'.join(props))
            profile_map[name]='['+', '.join(ids)+']'
        profile_maps.append('{'+', '.join(val(k)+': '+v for k,v in profile_map.items())+'}')
    mana=interaction['mana'];gem=mana['ManaGemBone:7409025516337681387'];tray=mana['tray_animation']
    props=['script = ExtResource("4")']
    for side in ('friendly','opposing'):
        d=mana[side+'_large_resource'];props += [side+'_counter_pose = '+mat(d['root_world_matrix']), side+'_counter_animation = '+val(d['animation'])]
    props += ['gem_pose = '+mat(gem['world_matrix']),'gem_local_position = '+vec(gem['local_position']),'gem_local_rotation = Quaternion('+', '.join(map(repr,gem['local_rotation']))+')','gem_local_scale = '+vec(gem['local_scale']),'crystal_spacing = '+repr(mana['crystal_placement']['phone_spacing_world_z']),'tray_reference_position = '+vec(tray['shown'])]
    for state in ('shown','hidden'):
        d=tray['aspect_position_bones']['ManaTray'+state.title()+'Bone']
        props.append('tray_'+state+'_positions = '+points([pos(d[k]) for k in ('m_minLocalPosition','m_wideLocalPosition','m_extraWideLocalPosition')]))
    for field in ('show_duration','hide_duration','show_ease','hide_ease'):props.append(field+' = '+val(tray[field]))
    sections.append('[sub_resource type="Resource" id="Mana"]\n'+'\n'.join(props))
    lines=['[gd_resource type="Resource" load_steps='+str(1+len(ext)+len(sections))+' format=3]']
    lines += [f'[ext_resource type="Script" path="res://scripts/resources/{name}.gd" id="{i+1}"]' for i,name in enumerate(ext)]
    lines += sections
    lines += ['[resource]\nscript = ExtResource("1")\nzones = Array[ExtResource("2")](['+', '.join('SubResource('+val(sid)+')' for sid in zone_ids)+'])\ncollider_profiles = '+profile_maps[0]+'\nvisual_profiles = '+profile_maps[1]+'\nend_turn_state_contract = '+val(interaction['end_turn']['enabled_rule'])+'\nmana = SubResource("Mana")']
    (OUT/'phone_board_layout.tres').write_text('\n\n'.join(lines)+'\n')

def write_camera():
    d=read('phone_camera')
    lines=['[gd_resource type="Resource" load_steps=2 format=3]','[ext_resource type="Script" path="res://scripts/resources/board_camera.gd" id="1"]','[resource]\nscript = ExtResource("1")']
    lines += ['root_transform = '+mat(camera_mat(d['root_transform'])),'camera_transform = '+mat(camera_mat(d['camera_transform'])),'field_of_view = '+repr(d['camera']['field of view']),'near_clip = '+repr(d['camera']['near clip plane']),'far_clip = '+repr(d['camera']['far clip plane']),'aspect_anchors = PackedFloat64Array('+', '.join(map(repr,d['aspect_anchors']))+')','aspect_positions = '+points([[p[0],p[1],-p[2]] for p in [pos(d['aspect_positions'][k]) for k in ('m_minLocalPosition','m_wideLocalPosition','m_extraWideLocalPosition')]])]
    (OUT/'phone_camera.tres').write_text('\n\n'.join(lines)+'\n')

if __name__=='__main__':
    OUT.mkdir(parents=True,exist_ok=True)
    write_layout();write_camera()
