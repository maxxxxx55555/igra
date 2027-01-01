"""Check the two passes that used to composite a black annulus."""
from pathlib import Path
import unittest


class RenderContract(unittest.TestCase):
    def test_no_beam_mask(self):
        source = Path("scripts/post_process_overlay.gd").read_text(encoding="utf8")
        self.assertNotIn("torch_loss(", source, "canvas still darkens the beam perimeter")
        include = Path("assets/shaders/torch_falloff.gdshaderinc").read_text(encoding="utf8")
        self.assertIn("const float torch_dim = 0.0;", include)
        self.assertNotIn("smoothstep", include)

    def test_mobile_paths(self):
        micro = Path("assets/shaders/micro_detail.gdshaderinc").read_text(encoding="utf8")
        self.assertIn("mobile_fast ? 0.0", micro)
        for shader in ("soviet_road", "soviet_facade", "height_fog_card", "monster_sculpt", "wet_asphalt", "prop_detail"):
            code = Path(f"assets/shaders/{shader}.gdshader").read_text(encoding="utf8")
            self.assertGreaterEqual(code.count("mobile_fast"), 2, shader)
            if shader == "soviet_road":
                self.assertLessEqual((code + micro).count("texture(") + (code + micro).count("textureGrad("), 14)


if __name__ == "__main__":
    unittest.main()
