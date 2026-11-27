import pathlib
import struct
import tempfile
import unittest
import zipfile
from unittest.mock import patch

from validate_askept import InvalidArchive, JSON_LIMIT, object_json, validate


GOLDEN = pathlib.Path(__file__).resolve().parents[1] / "examples" / "demo-townhouse.askept"
EOCD_SIZE = 22


class CentralDirectoryTests(unittest.TestCase):
    def setUp(self):
        self.golden = GOLDEN.read_bytes()
        self.assertEqual(self.golden[-EOCD_SIZE:-EOCD_SIZE + 4], b"PK\x05\x06")
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.path = pathlib.Path(workspace.name) / "test.askept"

    def validate_bytes(self, data):
        self.path.write_bytes(data)
        return validate(self.path)

    def reject_before_zipfile(self, data, message):
        with patch("validate_askept.zipfile.ZipFile") as zip_reader:
            with self.assertRaisesRegex(InvalidArchive, message):
                self.validate_bytes(data)
            zip_reader.assert_not_called()

    def zip64(self):
        end = self.golden[-EOCD_SIZE:]
        count, size, offset = struct.unpack_from("<HII", end, 10)
        zip64_record = struct.pack(
            "<4sQ2H2I4Q", b"PK\x06\x06", 44, 45, 45, 0, 0, count, count, size, offset
        )
        locator = struct.pack("<4sIQI", b"PK\x06\x07", 0, offset + size, 1)
        legacy = struct.pack("<4s4H2IH", b"PK\x05\x06", 0, 0, 0xFFFF, 0xFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0)
        return bytearray(self.golden[:-EOCD_SIZE] + zip64_record + locator + legacy)

    def test_ordinary_zip(self):
        self.assertEqual(self.validate_bytes(self.golden), validate(GOLDEN))

    def test_zip64(self):
        self.assertEqual(self.validate_bytes(self.zip64()), validate(GOLDEN))

    def test_zip64_local_sizes(self):
        with zipfile.ZipFile(GOLDEN) as source, zipfile.ZipFile(self.path, "w") as destination:
            for entry in source.infolist():
                with destination.open(entry.filename, "w", force_zip64=True) as member:
                    member.write(source.read(entry))
        self.assertEqual(validate(self.path), validate(GOLDEN))

    def test_truncated_eocd(self):
        self.reject_before_zipfile(self.golden[:-1], "truncated ZIP end")

    def test_absurd_central_directory_size(self):
        data = bytearray(self.golden)
        struct.pack_into("<I", data, len(data) - EOCD_SIZE + 12, JSON_LIMIT + 1)
        self.reject_before_zipfile(data, "central directory size")
        data64 = self.zip64()
        struct.pack_into("<Q", data64, len(data64) - EOCD_SIZE - 20 - 56 + 40, JSON_LIMIT + 1)
        self.reject_before_zipfile(data64, "central directory size")

    def test_malformed_zip64_locator(self):
        data = self.zip64()
        struct.pack_into("<Q", data, len(data) - EOCD_SIZE - 20 + 8, 1)
        self.reject_before_zipfile(data, "locator offset")

    def test_entry_count_is_bounded_before_zipfile(self):
        data = self.zip64()
        struct.pack_into("<QQ", data, len(data) - EOCD_SIZE - 20 - 56 + 24, 100001, 100001)
        self.reject_before_zipfile(data, "entry count")

    def test_json_structural_limits(self):
        for payload in (b"[" * 65 + b"0" + b"]" * 65, b"[" + b"0," * 2_000_000 + b"0]"):
            with self.assertRaisesRegex(InvalidArchive, "structural limits"):
                object_json(payload)
        self.assertEqual(object_json(br'{"x":"[[[{}\"]]]]"}'), {"x": '[[[{}"]]]]'})

    def test_json_strings_require_unicode_scalars(self):
        for payload in (br'{"\ud800": 1}', br'{"future": [{"name": "\uDC00"}]}'):
            with self.assertRaisesRegex(InvalidArchive, "unpaired Unicode surrogate"):
                object_json(payload)
        self.assertEqual(object_json(br'{"\ud83d\ude00": "\\ud800"}'), {"😀": r"\ud800"})

    def test_multidisk(self):
        data = bytearray(self.golden)
        struct.pack_into("<H", data, len(data) - EOCD_SIZE + 4, 1)
        self.reject_before_zipfile(data, "multi-disk ZIP")
        data64 = self.zip64()
        struct.pack_into("<I", data64, len(data64) - EOCD_SIZE - 4, 2)
        self.reject_before_zipfile(data64, "multi-disk ZIP64")

    def test_maximum_comment(self):
        data = self.golden[:-2] + struct.pack("<H", 65535) + b"c" * 65535
        self.assertEqual(self.validate_bytes(data), validate(GOLDEN))

    def test_ambiguous_end_marker_in_comment_is_rejected(self):
        comment = b"PK\x05\x06" + b"\x00" * (EOCD_SIZE - 4)
        data = self.golden[:-2] + struct.pack("<H", len(comment)) + comment
        self.reject_before_zipfile(data, "central directory bounds")


if __name__ == "__main__":
    unittest.main()
