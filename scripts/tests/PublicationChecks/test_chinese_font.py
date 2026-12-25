import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts'))
import chinese_font  # noqa: E402


def without(font, character):
    """The font with this character sent to the empty glyph, in every cmap table (format 4)."""
    font, code = bytearray(font), ord(character)
    at = next(at for at in range(12, len(font), 16) if font[at:at + 4] == b'cmap')
    cmap = struct.unpack('>I', font[at + 8:at + 12])[0]
    for i in range(struct.unpack('>H', font[cmap + 2:cmap + 4])[0]):
        table = cmap + struct.unpack('>I', font[cmap + 8 + 8 * i:cmap + 12 + 8 * i])[0]
        size = struct.unpack('>H', font[table + 6:table + 8])[0]
        word = lambda place: struct.unpack('>H', font[place:place + 2])[0]
        ends, starts = table + 14, table + 16 + size
        k = next(k for k in range(0, size, 2) if word(starts + k) <= code <= word(ends + k))
        place = starts + 2 * size + k
        if word(place):
            glyph = place + word(place) + 2 * (code - word(starts + k))
            font[glyph:glyph + 2] = b'\0\0'
        else:
            assert word(starts + k) == word(ends + k), 'a segment of one character'
            font[starts + size + k:starts + size + k + 2] = struct.pack('>H', -code % 65536)
    return bytes(font)


class ChineseFontChecks(unittest.TestCase):
    def test_every_chinese_text_is_drawn(self):
        self.assertEqual(chinese_font.missing(), [])
        self.assertGreater(len(chinese_font.wanted()), 800)

    def test_a_character_taken_out_of_the_font_is_named(self):
        font, taken = chinese_font.FONT.read_bytes(), 0
        for character in sorted(chinese_font.wanted()):
            try:
                less = without(font, character)
            except AssertionError:
                continue
            taken += 1
            self.assertEqual(chinese_font.missing(less), [character])
            if taken == 20:
                break
        self.assertEqual(taken, 20)

    def test_a_new_character_in_a_text_is_named(self):
        catalog = json.loads(chinese_font.CATALOG.read_text(encoding='utf-8'))
        catalog['strings']['Dragon'] = {'localizations': {
            'zh-Hans': {'variations': {'plural': {'other': {'stringUnit': {'state': 'needs_review', 'value': '%lld 龘 →'}}}}},
            'fr': {'stringUnit': {'state': 'translated', 'value': '鑫'}}}}
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'
            path.write_text(json.dumps(catalog), encoding='utf-8')
            self.assertEqual(chinese_font.missing(catalog=path), ['龘'])

    def test_the_licence_and_the_notice_travel_with_it(self):
        pc = ROOT / 'apps/pc'
        bundle = json.loads((pc / 'src-tauri/tauri.conf.json').read_text(encoding='utf-8'))['bundle']
        self.assertEqual(bundle['resources']['../ui/NotoSansSC-OFL.txt'], 'licenses/NotoSansSC-OFL.txt')
        self.assertIn('SIL OPEN FONT LICENSE Version 1.1', (pc / 'ui/NotoSansSC-OFL.txt').read_text(encoding='utf-8'))
        for notice in (ROOT / 'NOTICE', pc / 'NOTICE'):
            self.assertIn('Noto Sans SC', notice.read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
