"""tadam.seated: the see-through from black + white, the ground shadow dropped, the box of the standing figure."""
import numpy as np

from tadam import seated


def _on(bg: int, fig: tuple[int, int, int], box, shadow=None) -> np.ndarray:
    im = np.full((100, 60, 3), bg, np.uint8)
    if shadow:
        y0, y1, x0, x1 = shadow
        im[y0:y1, x0:x1] = (im[y0:y1, x0:x1] * 0.72).astype(np.uint8)      # black at 0.28
    y0, y1, x0, x1 = box
    im[y0:y1, x0:x1] = fig
    return im


def test_matte_gives_the_figure_and_drops_the_shadow():
    box, sh = (40, 90, 20, 40), (88, 94, 10, 50)
    rgba = seated.matte(_on(0, (200, 120, 40), box, sh), _on(255, (200, 120, 40), box, sh))
    assert rgba[60, 30, 3] > 0.99 and abs(rgba[60, 30, 0] - 200 / 255) < 0.01
    assert rgba[92, 12, 3] == 0                         # the shadow beside the figure is gone
    assert rgba[5, 5, 3] == 0                           # the ground


def test_cut_is_as_tall_as_standing_with_the_feet_at_the_bottom():
    stand = np.zeros((100, 60, 4), np.float32)
    stand[10:90, 25:35, 3] = 1                          # standing: 80 tall, soles at 89
    sit = np.zeros((100, 60, 4), np.float32)
    sit[40:92, 15:45, 3] = 1                            # seated: lower and wider, feet at 91
    out = seated.cut(stand, sit)
    assert out.shape[0] == 80                           # the standing figure's height
    assert out[-1, :, 3].max() == 1                     # the seated feet on the bottom row
    assert out[: 80 - 52, :, 3].max() == 0              # the empty top
    assert out.shape[1] >= 30
