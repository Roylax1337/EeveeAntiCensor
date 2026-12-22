"""Offline, deterministic regression tests for the optional Eevee interface."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from prepare_eevee import LIBRARY_METADATA, library_supported, replace


class Compatibility(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "include").mkdir()
        self.header = self.root / "include/Tweak.h"
        self.provider = self.root / "PixieArtistDownloads.m"
        self.header.write_text("""
            BOOL EeveePixieDownloadsAvailable(void);
            void EeveePixieFetchLyricsMetadata(NSString *trackURI,
                void (^completion)(NSDictionary *_Nullable metadata));
            dispatch_block_t _Nullable EeveePixieReadDownloadedTrackURIs(
                void (^completion)(NSArray<NSString *> *_Nullable tracks));
        """)
        self.provider.write_text("""
            BOOL EeveePixieDownloadsAvailable(void) { return NO; }
            void EeveePixieFetchLyricsMetadata(NSString *trackURI, void (^completion)(NSDictionary *)) {}
            dispatch_block_t EeveePixieReadDownloadedTrackURIs(void (^completion)(NSArray<NSString *> *)) {
                return nil;
            }
        """)

    def test_api_change_disables_only_bridge(self):
        self.assertTrue(library_supported(self.root))
        self.header.write_text(self.header.read_text().replace("dispatch_block_t", "id"))
        self.assertFalse(library_supported(self.root))
        self.header.unlink()
        self.assertFalse(library_supported(self.root))

    def test_metadata_change_preserves_id_only_downloads(self):
        self.assertTrue(library_supported(self.root, (LIBRARY_METADATA,)))
        self.header.write_text(self.header.read_text().replace("NSDictionary", "id"))
        self.assertFalse(library_supported(self.root, (LIBRARY_METADATA,)))
        self.assertTrue(library_supported(self.root))

    def test_no_implementation(self):
        self.provider.write_text("/* " + self.provider.read_text() + " */")
        self.assertFalse(library_supported(self.root))
        self.provider.unlink()
        self.assertFalse(library_supported(self.root))

    def test_required_anchors_fail_closed(self):
        for text in ("unrelated", "target target"):
            self.provider.write_text(text)
            with self.assertRaises(ValueError):
                replace(self.provider, "target", "new")
            self.assertEqual(self.provider.read_text(), text)


if __name__ == "__main__":
    unittest.main()
