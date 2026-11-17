"""Offline migration of archived phone input geometry into editable Godot assets.

Run from any directory. This intentionally replaces the resource from extraction
history; normal development edits resources/layout/phone_input_hitboxes.tres.
"""
import json
from pathlib import Path
from migrate_board_layout import val, mat, bounds, pos

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'assets/native_cards/phone_input_hitboxes.json'
DESTINATION = ROOT / 'resources/layout/phone_input_hitboxes.tres'


def migrate():
    rows = json.loads(SOURCE.read_text())['rows']
    sections = []
    region_ids = []
    for i, (key, row) in enumerate(rows.items()):
        members = []
        for j, member in enumerate(row['serialized_active_chain']):
            sid = f'Member_{i}_{j}'
            members.append(sid)
            sections.append(f'[sub_resource type="Resource" id="{sid}"]\n'
                            'script = ExtResource("3")\n'
                            'member_name = &' + val(member['name']) + '\n'
                            'active = ' + val(member['active']) + '\n'
                            'layer = ' + str(member['layer']))
        boxes = []
        for j, box in enumerate(row['colliders']):
            sid = f'Box_{i}_{j}'
            boxes.append(sid)
            sections.append(f'[sub_resource type="Resource" id="{sid}"]\n'
                            'script = ExtResource("4")\n'
                            'source_id = ' + str(box['id']) + '\n'
                            'collider_type = &' + val(box['type']) + '\n'
                            'enabled = ' + val(box['enabled']) + '\n'
                            'is_trigger = ' + val(box['is_trigger']) + '\n'
                            'bounds = ' + bounds(pos(box['data']['m_Center']), pos(box['data']['m_Size'])))
        sid = f'Region_{i}'
        region_ids.append(sid)
        sections.append(f'[sub_resource type="Resource" id="{sid}"]\n'
                        'script = ExtResource("2")\n'
                        'source_key = &' + val(key) + '\n'
                        'hierarchy = PackedStringArray(' + ', '.join(map(val, row['chain_child_to_root'])) + ')\n'
                        'world_pose = ' + mat(row['phone_world_matrix']) + '\n'
                        'layer = ' + str(row['layer']) + '\n'
                        'active_chain = Array[ExtResource("3")]([' + ', '.join('SubResource(' + val(s) + ')' for s in members) + '])\n'
                        'colliders = Array[ExtResource("4")]([' + ', '.join('SubResource(' + val(s) + ')' for s in boxes) + '])')
    scripts = ['phone_input_hitbox_set', 'phone_input_region', 'phone_input_member', 'phone_input_box']
    lines = [f'[gd_resource type="Resource" load_steps={1+len(scripts)+len(sections)} format=3]']
    lines += [f'[ext_resource type="Script" path="res://scripts/resources/{name}.gd" id="{i+1}"]' for i, name in enumerate(scripts)]
    lines += sections
    lines += ['[resource]\nscript = ExtResource("1")\nregions = Array[ExtResource("2")]([' + ', '.join('SubResource(' + val(s) + ')' for s in region_ids) + '])']
    DESTINATION.write_text('\n\n'.join(lines) + '\n')


if __name__ == '__main__':
    migrate()
