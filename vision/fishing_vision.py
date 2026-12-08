"""AutoPetit fishing vision — ported from MaaPetit agent/fishing_vision.py (bite + red line + HUD)."""
from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
import math
from pathlib import Path

import cv2
import numpy as np

REFERENCE_SIZE = (1280, 720)


def default_image_root() -> Path:
    """Resolve `assets/fishing` for source runs and frozen `vision/fishing_worker.exe`."""
    import os
    import sys

    env = os.environ.get("AUTOPETIT_ROOT", "").strip()
    if env:
        return Path(env) / "assets" / "fishing"
    if getattr(sys, "frozen", False):
        # vision/fishing_worker.exe -> <root>/assets/fishing
        return Path(sys.executable).resolve().parent.parent / "assets" / "fishing"
    return Path(__file__).resolve().parent.parent / "assets" / "fishing"

# Normalized 1280x720 ROIs (scaled 2/3 from 1920x1080 verified coordinates).
BITE_SEARCH_ROI = (80, 40, 1120, 620)
TOOL_TAB_ROI = (1175, 570, 90, 60)
ROD_ACTION_ROI = (1118, 632, 74, 80)
# While aiming (holding LMB) or with the line cast in water, jump & Tab hide and
# the same white fishing-rod action silhouette shifts +70 px to the right (x: 1133 -> 1203).
ROD_ACTION_ACTIVE_ROI = (1188, 632, 74, 80)
WHEEL_SEARCH_ROI = (400, 140, 480, 460)
WHEEL_BADGE_ROI = (1050, 70, 220, 80)
WHEEL_CENTER_XY = (640, 360)
WHEEL_ROD_DEFAULT_XY = (642, 206)
RED_LINE_ROI = (80, 100, 1120, 480)

# MaaPetit baseline scale order (stability first).
BITE_SCALES = (0.72, 0.80, 0.88, 0.96, 1.00, 1.08, 1.18, 1.30)
BITE_CC_THRESHOLD = 0.78
BITE_SQ_THRESHOLD = 0.70
ASSIST_DIM_ROD_BITE_CC_THRESHOLD = 0.90
ASSIST_DIM_ROD_BITE_SQ_THRESHOLD = 0.92

TOOL_TAB_CC_THRESHOLD = 0.75
TOOL_TAB_SQ_THRESHOLD = 0.75
ROD_ACTION_CC_THRESHOLD = 0.62
FULLSCREEN_ROD_SCALES = (1.0, 0.95, 0.90, 0.85)
ASSIST_DIM_ROD_MIN_BRIGHTNESS = 170
WHEEL_ROD_CC_THRESHOLD = 0.62
VK_TAB = 0x09

# Reeling & anti-snap control timings (grounded in 《星布谷地》 fishing mechanics:
# across all 7 sea-fish struggle profiles, continuous pull during a red danger state snaps
# the line at 0.80s, ANY single non-input render frame resets the danger timer to 0.0s,
# red-state exit also requires a non-input frame once its duration elapses, and pulling
# during red always beats releasing by 0.25-1.30 m/s).
INITIAL_LIFT_HOLD_S = 1.10
RED_HOLD_S = 0.16
RED_RELEASE_S = 0.045
RED_CLEAR_CONFIRM_FRAMES = 1
# Backward-compatible aliases (old pulsed-tap naming).
RED_TAP_PULSE_S = RED_HOLD_S
RED_TAP_INTERVAL_S = RED_HOLD_S + RED_RELEASE_S
# HDR red-blind safety heartbeat: caps continuous hold well below the 0.80s snap ceiling
# (~91% duty cycle) ONLY when Windows HDR is active (washing out HSV red detection).
# Normal SDR sessions keep 100% pure continuous hold whenever no red line is present.
HDR_HEARTBEAT_HOLD_S = 0.48
HDR_HEARTBEAT_RELEASE_S = 0.045
# Minimum continuous hold before an entry-red flush fires (avoids double-flushing on 1-frame flicker).
_RED_ENTRY_MIN_HOLD_S = 0.08
_RED_EVENT_DEBOUNCE_S = 0.35


@dataclass(frozen=True)
class BiteHit:
    scale: float
    cc_score: float
    sq_score: float
    box: tuple[int, int, int, int]

def _lines_compatible(
    a: tuple[int, int, int, int],
    b: tuple[int, int, int, int],
    *,
    max_angle_deg: float = 18.0,
    max_perp_px: float = 24.0,
) -> bool:
    """Return True if two line segments share orientation and lie near the same line."""
    ax1, ay1, ax2, ay2 = a
    bx1, by1, bx2, by2 = b
    avx, avy = float(ax2 - ax1), float(ay2 - ay1)
    bvx, bvy = float(bx2 - bx1), float(by2 - by1)
    alen = math.hypot(avx, avy)
    if alen < 1.0:
        return False
    angle_a = math.atan2(avy, avx)
    angle_b = math.atan2(bvy, bvx)
    angle_diff = abs((angle_b - angle_a + math.pi / 2.0) % math.pi - math.pi / 2.0)
    if angle_diff >= math.radians(max_angle_deg):
        return False
    mx = (bx1 + bx2) * 0.5 - ax1
    my = (by1 + by2) * 0.5 - ay1
    perp = abs(avx * my - avy * mx) / alen
    return perp <= max_perp_px


def _segments_match_static_bg(
    seg: tuple[int, int, int, int],
    bg_seg: tuple[int, int, int, int],
    *,
    max_angle_deg: float = 18.0,
    max_perp_px: float = 28.0,
    margin_px: float = 36.0,
) -> bool:
    """Return True when `seg` overlaps a static background segment sampled during the white-line lift."""
    if not _lines_compatible(seg, bg_seg, max_angle_deg=max_angle_deg, max_perp_px=max_perp_px):
        return False
    bx1, by1, bx2, by2 = bg_seg
    bvx, bvy = float(bx2 - bx1), float(by2 - by1)
    blen = math.hypot(bvx, bvy)
    if blen < 1.0:
        return False
    ux, uy = bvx / blen, bvy / blen
    ax1, ay1, ax2, ay2 = seg
    p1 = (ax1 - bx1) * ux + (ay1 - by1) * uy
    p2 = (ax2 - bx1) * ux + (ay2 - by1) * uy
    lo, hi = (p1, p2) if p1 <= p2 else (p2, p1)
    return hi >= -margin_px and lo <= blen + margin_px


class RoundLineLock:
    """Latch a broad search region around the active fishing line for the current reel round.

    Once two geometrically compatible line observations confirm the line's position,
    restricting subsequent checks to a padded bounding box around that line prevents
    unrelated red shore/lantern/NPC details elsewhere in the water band from triggering
    false anti-snap pauses.
    """

    def __init__(self, bounds: tuple[int, int, int, int] = RED_LINE_ROI):
        self._bounds = bounds
        self.region: tuple[int, int, int, int] | None = None
        self._anchor: tuple[int, int, int, int] | None = None
        self._box: tuple[int, int, int, int] | None = None
        self._samples = 0

    def reset(self) -> None:
        self.region = None
        self._anchor = None
        self._box = None
        self._samples = 0

    def observe(self, line: tuple[int, int, int, int] | None) -> tuple[int, int, int, int] | None:
        if self.region is not None or line is None:
            return self.region
        x1, y1, x2, y2 = line
        seg_box = (min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2))
        if self._anchor is not None and _lines_compatible(self._anchor, line):
            ax0, ay0, ax1, ay1 = self._box or seg_box
            self._box = (min(ax0, seg_box[0]), min(ay0, seg_box[1]), max(ax1, seg_box[2]), max(ay1, seg_box[3]))
            self._samples += 1
        else:
            self._anchor = line
            self._box = seg_box
            self._samples = 1
        if self._samples >= 2 and self._box is not None:
            bx, by, bw, bh = self._bounds
            x0 = max(bx, self._box[0] - 110)
            y0 = max(by, self._box[1] - 75)
            x1_clamped = min(bx + bw, self._box[2] + 110)
            y1_clamped = min(by + bh, self._box[3] + 75)
            if x1_clamped - x0 >= 140 and y1_clamped - y0 >= 60:
                self.region = (x0, y0, x1_clamped - x0, y1_clamped - y0)
        return self.region


class FishingVision:
    """Fast local OpenCV detectors for 《星布谷地》 fishing cues (1280x720)."""

    def __init__(self, image_root: Path | None = None, *, fullscreen: bool = False):
        self._fullscreen = fullscreen
        if image_root is None:
            image_root = default_image_root()
        self._image_root = Path(image_root)
        self._bite_templates: list[tuple[float, np.ndarray]] = []
        self._bite_templates_half: list[tuple[float, np.ndarray]] = []
        self._max_bite_dim: int = 32
        self._tool_tab: np.ndarray | None = None
        self._rod_action_templates: list[np.ndarray] = []
        self._wheel_rod_mask: np.ndarray | None = None
        self._load_templates()

    def _load_bgr(self, filename: str) -> np.ndarray | None:
        path = self._image_root / filename
        if not path.is_file():
            return None
        raw = cv2.imdecode(np.fromfile(str(path), dtype=np.uint8), cv2.IMREAD_UNCHANGED)
        if raw is None or raw.ndim != 3:
            return None
        return np.ascontiguousarray(raw[:, :, :3])

    def _load_gray(self, filename: str) -> np.ndarray | None:
        path = self._image_root / filename
        if not path.is_file():
            return None
        raw = cv2.imdecode(np.fromfile(str(path), dtype=np.uint8), cv2.IMREAD_GRAYSCALE)
        if raw is None or raw.ndim != 2:
            return None
        return np.ascontiguousarray(raw)

    def _load_templates(self) -> None:
        bite = self._load_bgr("bite_icon.png")
        if bite is not None:
            bh, bw = bite.shape[:2]
            max_dim = 0
            for scale in BITE_SCALES:
                sw = max(8, int(round(bw * scale)))
                sh = max(8, int(round(bh * scale)))
                interp = cv2.INTER_AREA if scale < 1.0 else cv2.INTER_CUBIC
                scaled = bite if abs(scale - 1.0) < 1e-6 else cv2.resize(bite, (sw, sh), interpolation=interp)
                scaled_c = np.ascontiguousarray(scaled)
                self._bite_templates.append((scale, scaled_c))
                max_dim = max(max_dim, sw, sh)
                hw = max(5, int(round(sw * 0.5)))
                hh = max(5, int(round(sh * 0.5)))
                half = cv2.resize(scaled_c, (hw, hh), interpolation=cv2.INTER_AREA)
                self._bite_templates_half.append((scale, np.ascontiguousarray(half)))
            if max_dim > 0:
                self._max_bite_dim = max_dim
        self._tool_tab = self._load_bgr("tool_tab.png")
        rod_action = self._load_gray("rod_action_icon.png")
        if rod_action is not None:
            scales = FULLSCREEN_ROD_SCALES if self._fullscreen else (1.0,)
            self._rod_action_templates = [
                rod_action if scale == 1.0 else
                cv2.resize(rod_action, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
                for scale in scales
            ]
        self._wheel_rod_mask = self._load_gray("wheel_rod_icon.png")

    @property
    def bite_ready(self) -> bool:
        return bool(self._bite_templates)

    @property
    def tool_tab_ready(self) -> bool:
        return self._tool_tab is not None

    @property
    def rod_action_ready(self) -> bool:
        return bool(self._rod_action_templates)

    def _match_bite_in_crop(
        self,
        sub: np.ndarray,
        ox: int,
        oy: int,
        best: BiteHit | None,
    ) -> BiteHit | None:
        sh, sw = sub.shape[:2]
        for scale, tpl in self._bite_templates:
            th, tw = tpl.shape[:2]
            if sh < th or sw < tw:
                continue
            cc_map = cv2.matchTemplate(sub, tpl, cv2.TM_CCOEFF_NORMED)
            _, max_val, _, max_loc = cv2.minMaxLoc(cc_map)
            cc_score = float(max_val)
            if cc_score < BITE_CC_THRESHOLD:
                continue
            lx, ly = int(max_loc[0]), int(max_loc[1])
            patch = sub[ly : ly + th, lx : lx + tw]
            sq_val = float(cv2.matchTemplate(patch, tpl, cv2.TM_SQDIFF_NORMED)[0, 0])
            sq_score = 1.0 - sq_val
            if sq_score < BITE_SQ_THRESHOLD:
                continue
            if best is None or cc_score > best.cc_score:
                best = BiteHit(
                    scale=scale,
                    cc_score=cc_score,
                    sq_score=sq_score,
                    box=(ox + lx, oy + ly, tw, th),
                )
        return best

    @staticmethod
    def _clamp_roi(
        roi: tuple[int, int, int, int] | None,
        frame_w: int,
        frame_h: int,
        default: tuple[int, int, int, int] = BITE_SEARCH_ROI,
    ) -> tuple[int, int, int, int]:
        rx, ry, rw, rh = default if roi is None else roi
        rx = max(0, min(int(rx), max(0, frame_w - 1)))
        ry = max(0, min(int(ry), max(0, frame_h - 1)))
        rw = max(16, min(int(rw), frame_w - rx))
        rh = max(16, min(int(rh), frame_h - ry))
        return (rx, ry, rw, rh)

    def detect_bite(
        self,
        frame: np.ndarray,
        *,
        search_roi: tuple[int, int, int, int] | None = None,
    ) -> BiteHit | None:
        """Multi-scale shape + color match for the golden hook bite icon (MaaPetit baseline).

        Pre-filters the search ROI at half resolution for compact warm-gold clusters
        and runs exact full-resolution 8-scale template matching only inside padded
        candidate boxes, falling back to a half-resolution coarse-to-fine pyramid when
        warm tones cover a large area.

        `search_roi` (x,y,w,h in 1280x720) narrows the scan to AutoPetit's heightened
        content recognition rect; defaults to `BITE_SEARCH_ROI`.
        """
        if not self._bite_templates:
            return None
        fh, fw = frame.shape[:2]
        rx, ry, rw, rh = self._clamp_roi(search_roi, fw, fh)
        crop = frame[ry : ry + rh, rx : rx + rw]
        ch, cw = crop.shape[:2]
        if ch < 16 or cw < 16:
            return None

        # 1. Half-res INTER_AREA luminous-gold candidate localization (avoids stride aliasing
        #    and reuses `crop_half` in step 2 coarse-to-fine pyramid fallback).
        # The bite icon is >60% bright UI gold (V_med~243, R~243, G~205, B~95), well above
        # sunlit/sunset beach sand (R~160..195).
        crop_half = cv2.resize(
            crop,
            (max(8, cw // 2), max(8, ch // 2)),
            interpolation=cv2.INTER_AREA,
        )
        hh_c, hw_c = crop_half.shape[:2]
        sx = cw / float(hw_c)
        sy = ch / float(hh_c)
        hb = crop_half[:, :, 0].astype(np.int16)
        hg = crop_half[:, :, 1].astype(np.int16)
        hr = crop_half[:, :, 2].astype(np.int16)
        gold_half = (
            (hr >= 200)
            & (hg >= 150)
            & ((hr - hb) >= 65)
            & ((hg - hb) >= 35)
        ).astype(np.uint8) * 255

        if int(cv2.countNonZero(gold_half)) < 8:
            return None

        gold_dil = cv2.dilate(
            gold_half,
            cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)),
        )
        num_g, _, stats_g, _ = cv2.connectedComponentsWithStats(gold_dil)
        pad = self._max_bite_dim + 12
        boxes: list[tuple[int, int, int, int]] = []
        for lbl in range(1, num_g):
            gx, gy, gw, gh, _ = stats_g[lbl]
            # Verify raw golden pixels inside component (even 0.72x bite icon has ~28+ half-res px).
            raw_px = int(cv2.countNonZero(gold_half[gy : gy + gh, gx : gx + gw]))
            if raw_px < 8:
                continue
            x0 = max(0, int(int(gx) * sx) - pad)
            y0 = max(0, int(int(gy) * sy) - pad)
            x1 = min(cw, int(int(gx + gw) * sx) + 1 + pad)
            y1 = min(ch, int(int(gy + gh) * sy) + 1 + pad)
            boxes.append((x0, y0, x1, y1))

        if not boxes:
            return None

        # Merge overlapping candidate boxes to avoid redundant template matching.
        merged: list[list[int]] = []
        for x0, y0, x1, y1 in sorted(boxes):
            placed = False
            for mb in merged:
                if x0 <= mb[2] and x1 >= mb[0] and y0 <= mb[3] and y1 >= mb[1]:
                    mb[0] = min(mb[0], x0)
                    mb[1] = min(mb[1], y0)
                    mb[2] = max(mb[2], x1)
                    mb[3] = max(mb[3], y1)
                    placed = True
                    break
            if not placed:
                merged.append([x0, y0, x1, y1])

        total_area = sum((b[2] - b[0]) * (b[3] - b[1]) for b in merged)
        best: BiteHit | None = None
        if total_area <= int(cw * ch * 0.20) and len(merged) <= 10:
            for x0, y0, x1, y1 in merged:
                best = self._match_bite_in_crop(crop[y0:y1, x0:x1], rx + x0, ry + y0, best)
            return best

        # 2. Coarse-to-fine 0.5x fallback when bright warm sand/glint fills >20% of ROI (or >10 boxes);
        # directly reuses `crop_half` computed above to avoid a duplicate INTER_AREA resize.
        peaks: list[tuple[float, int, int]] = []
        coarse_thresh = BITE_CC_THRESHOLD - 0.16
        for _, tpl_h in self._bite_templates_half:
            th, tw = tpl_h.shape[:2]
            if hh_c < th or hw_c < tw:
                continue
            cc_h = cv2.matchTemplate(crop_half, tpl_h, cv2.TM_CCOEFF_NORMED)
            _, mv, _, ml = cv2.minMaxLoc(cc_h)
            if float(mv) >= coarse_thresh:
                peaks.append((float(mv), int(round(int(ml[0]) * sx)), int(round(int(ml[1]) * sy))))
        peaks.sort(key=lambda item: item[0], reverse=True)
        chosen: list[tuple[int, int]] = []
        for _, px, py in peaks:
            if all(abs(px - ox) > 24 or abs(py - oy) > 24 for ox, oy in chosen):
                chosen.append((px, py))
                if len(chosen) >= 4:
                    break
        for px, py in chosen:
            x0 = max(0, px - pad)
            y0 = max(0, py - pad)
            x1 = min(cw, px + self._max_bite_dim + pad)
            y1 = min(ch, py + self._max_bite_dim + pad)
            best = self._match_bite_in_crop(crop[y0:y1, x0:x1], rx + x0, ry + y0, best)
        return best

    def tool_tab_scores(self, frame: np.ndarray) -> tuple[float, float]:
        if self._tool_tab is None:
            return (0.0, 0.0)
        rx, ry, rw, rh = TOOL_TAB_ROI
        crop = frame[ry : ry + rh, rx : rx + rw]
        th, tw = self._tool_tab.shape[:2]
        if crop.shape[0] < th or crop.shape[1] < tw:
            return (0.0, 0.0)
        cc_map = cv2.matchTemplate(crop, self._tool_tab, cv2.TM_CCOEFF_NORMED)
        _, max_val, _, max_loc = cv2.minMaxLoc(cc_map)
        cc_score = float(max_val)
        lx, ly = int(max_loc[0]), int(max_loc[1])
        patch = crop[ly : ly + th, lx : lx + tw]
        sq_score = 1.0 - float(cv2.matchTemplate(patch, self._tool_tab, cv2.TM_SQDIFF_NORMED)[0, 0])
        return (cc_score, sq_score)

    def is_tool_visible(self, frame: np.ndarray, runtime=None, *, allow_ocr: bool = False) -> bool:
        """Return True when the bottom-right `Tab` tool indicator is visible (idle / not fishing)."""
        if self._tool_tab is not None:
            cc_score, sq_score = self.tool_tab_scores(frame)
            if cc_score >= TOOL_TAB_CC_THRESHOLD and sq_score >= TOOL_TAB_SQ_THRESHOLD:
                return True
        if allow_ocr and runtime is not None:
            hits = runtime.ocr(roi=TOOL_TAB_ROI, frame=frame)
            for hit in hits:
                if "tab" in hit.text.lower():
                    return True
        return False

    def rod_action_score(
        self,
        frame: np.ndarray,
        *,
        roi: tuple[int, int, int, int] = ROD_ACTION_ROI,
        min_brightness: int = 195,
    ) -> float:
        """Match the skin-independent bottom-right white fishing-rod action silhouette."""
        if not self._rod_action_templates:
            return 0.0
        rx, ry, rw, rh = roi
        crop = frame[ry : ry + rh, rx : rx + rw]
        if not crop.size:
            return 0.0
        hsv = cv2.cvtColor(crop, cv2.COLOR_BGR2HSV)
        white_mask = ((hsv[:, :, 2] >= min_brightness) & (hsv[:, :, 1] <= 60)).astype(np.uint8) * 255
        if int(np.count_nonzero(white_mask)) < 80:
            return 0.0
        h, w = white_mask.shape
        return max(
            (float(cv2.matchTemplate(white_mask, template, cv2.TM_CCOEFF_NORMED).max())
             for template in self._rod_action_templates
             if template.shape[0] <= h and template.shape[1] <= w),
            default=0.0,
        )

    def is_fishing_rod_equipped(self, frame: np.ndarray) -> bool:
        """Return True when the bottom-right HUD shows the fishing rod as the idle active tool."""
        return self.rod_action_score(frame) >= ROD_ACTION_CC_THRESHOLD

    def is_fishing_rod_active(self, frame: np.ndarray) -> bool:
        """Return True when the rod icon is in its shifted active slot (aiming or cast in water).

        Requires the `Tab` tool-wheel badge to be hidden (when template is loaded) so normal idle
        tools near the jump icon cannot trigger a false positive.
        """
        if self.tool_tab_ready and self.is_tool_visible(frame):
            return False
        return self.rod_action_score(frame, roi=ROD_ACTION_ACTIVE_ROI) >= ROD_ACTION_CC_THRESHOLD

    def detect_assist_bite(
        self,
        frame: np.ndarray,
        *,
        tab_visible: bool | None = None,
        search_roi: tuple[int, int, int, int] | None = None,
    ) -> BiteHit | None:
        """Confirm a resident reel cue, including a dim full-screen fishing HUD."""
        if tab_visible is None:
            tab_visible = self.is_tool_visible(frame)
        if tab_visible:
            return None
        if not self.rod_action_ready or self.rod_action_score(frame, roi=ROD_ACTION_ACTIVE_ROI) >= ROD_ACTION_CC_THRESHOLD:
            return self.detect_bite(frame, search_roi=search_roi)
        if not self._fullscreen or self.is_fishing_rod_equipped(frame):
            return None
        dim_score = self.rod_action_score(
            frame, roi=ROD_ACTION_ACTIVE_ROI, min_brightness=ASSIST_DIM_ROD_MIN_BRIGHTNESS,
        )
        if dim_score < ROD_ACTION_CC_THRESHOLD:
            return None
        bite = self.detect_bite(frame, search_roi=search_roi)
        if (bite is not None and bite.cc_score >= ASSIST_DIM_ROD_BITE_CC_THRESHOLD
                and bite.sq_score >= ASSIST_DIM_ROD_BITE_SQ_THRESHOLD):
            return bite
        return None

    def find_wheel_rod_slot(self, frame: np.ndarray) -> tuple[int, int] | None:
        """Locate the fishing rod icon inside an open Tab radial tool wheel (1280x720)."""
        if self._wheel_rod_mask is None:
            return None
        rx, ry, rw, rh = WHEEL_SEARCH_ROI
        crop = frame[ry : ry + rh, rx : rx + rw]
        th, tw = self._wheel_rod_mask.shape[:2]
        if crop.shape[0] < th or crop.shape[1] < tw:
            return None
        hsv = cv2.cvtColor(crop, cv2.COLOR_BGR2HSV)
        bright_bg = (hsv[:, :, 2] >= 170).astype(np.uint8) * 255
        bright_dil = cv2.dilate(bright_bg, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)))
        glyph_mask = ((hsv[:, :, 2] < 135) & (bright_dil > 0)).astype(np.uint8) * 255
        if int(np.count_nonzero(glyph_mask)) < 120:
            return None
        res = cv2.matchTemplate(glyph_mask, self._wheel_rod_mask, cv2.TM_CCOEFF_NORMED)
        _, max_val, _, max_loc = cv2.minMaxLoc(res)
        if float(max_val) < WHEEL_ROD_CC_THRESHOLD:
            return None
        return (rx + int(max_loc[0]) + tw // 2, ry + int(max_loc[1]) + th // 2)

    @staticmethod
    def is_wheel_slot_highlighted(frame: np.ndarray, slot_xy: tuple[int, int]) -> bool:
        """Return True when the Tab wheel slot at `slot_xy` has the bright golden selection fill."""
        h, w = frame.shape[:2]
        cx, cy = int(slot_xy[0]), int(slot_xy[1])
        x0, y0 = max(0, cx - 48), max(0, cy - 48)
        x1, y1 = min(w, cx + 48), min(h, cy + 48)
        if x1 <= x0 or y1 <= y0:
            return False
        hsv = cv2.cvtColor(frame[y0:y1, x0:x1], cv2.COLOR_BGR2HSV)
        gold = (
            (hsv[:, :, 0] >= 14)
            & (hsv[:, :, 0] <= 36)
            & (hsv[:, :, 1] >= 95)
            & (hsv[:, :, 2] >= 185)
        )
        return int(np.count_nonzero(gold)) >= 900

    @staticmethod
    def detect_red_line(
        frame: np.ndarray,
        region: tuple[int, int, int, int] | None = None,
        *,
        ignore_segments: Iterable[tuple[int, int, int, int]] = (),
    ) -> tuple[int, int, int, int] | None:
        """Detect the taut thin red fishing line (anti-snap signal) and return its 1280x720 segment.

        Combines HSV vivid/AA red masks with continuous two-sided redness-ridge verification
        (rejecting smooth sunset sand gradients, wet shorelines, bridge edges, and solid red
        props that binary masks slice into thin contours) plus optional static-background
        segment exclusion learned during the guaranteed white-line hookset lift.
        """
        rx, ry, rw, rh = region if region is not None else RED_LINE_ROI
        fh, fw = frame.shape[:2]
        rx = max(0, min(fw - 1, int(rx)))
        ry = max(0, min(fh - 1, int(ry)))
        rw = max(1, min(fw - rx, int(rw)))
        rh = max(1, min(fh - ry, int(rh)))
        roi = frame[ry : ry + rh, rx : rx + rw]
        hsv = cv2.cvtColor(roi, cv2.COLOR_BGR2HSV)

        # Game danger fishing line is vivid bright red RGBA(1.0, 0.175, 0.175) across all 23 fish
        # configs; under Unity URP ACES Filmic + sunset grading, bright emissive danger red shifts
        # up to H=5..8 (V~250) while non-danger orange struggle states sit at H=13..20.
        # Tier 1 (vivid red, day/sunset/night):
        # - High hue [166, 179]: cool/water-blended red; excludes purple Bazaar tiles (H<=162)
        #   and dull dark wet shoreline sand borders (S<=95, V<=135).
        # - Pure red [0, 2]: matches linear/sRGB and gamma-blended red core.
        # - Warm red [3, 8]: high saturation & brightness catches sunset ACES-skewed danger red
        #   while the two-sided continuous redness-ridge check rejects sunset sand gradients.
        # Tier 2 (bright AA pure red): catches thin 1.5-2px anti-aliased red lines over sunlit teal
        # water, white caustics, and surf foam where saturation dips to 75..110 while brightness stays high.
        mask_high_vivid = cv2.inRange(hsv, np.array([166, 110, 140], dtype=np.uint8), np.array([179, 255, 255], dtype=np.uint8))
        mask_pure_vivid = cv2.inRange(hsv, np.array([0, 130, 150], dtype=np.uint8), np.array([2, 255, 255], dtype=np.uint8))
        mask_warm_vivid = cv2.inRange(hsv, np.array([3, 185, 180], dtype=np.uint8), np.array([8, 255, 255], dtype=np.uint8))
        mask_high_aa = cv2.inRange(hsv, np.array([170, 75, 165], dtype=np.uint8), np.array([179, 255, 255], dtype=np.uint8))
        mask_pure_aa = cv2.inRange(hsv, np.array([0, 95, 180], dtype=np.uint8), np.array([2, 255, 255], dtype=np.uint8))
        red_mask = cv2.bitwise_or(cv2.bitwise_or(mask_high_vivid, mask_pure_vivid), mask_warm_vivid)
        red_mask = cv2.bitwise_or(red_mask, cv2.bitwise_or(mask_high_aa, mask_pure_aa))

        if int(cv2.countNonZero(red_mask)) < 60:
            return None

        dilated = cv2.dilate(red_mask, np.ones((3, 3), dtype=np.uint8), iterations=1)
        # HoughLinesP measures Chebyshev projection max(|dx|,|dy|), so minLineLength=55 is required
        # to avoid dropping 45-degree diagonal close-range lines of Euclidean length 75..113px.
        lines = cv2.HoughLinesP(
            dilated,
            rho=1,
            theta=math.pi / 180.0,
            threshold=22,
            minLineLength=55,
            maxLineGap=16,
        )
        if lines is None or len(lines) == 0:
            return None

        candidates = sorted(
            (
                (math.hypot(int(item[0][2]) - int(item[0][0]), int(item[0][3]) - int(item[0][1])), tuple(int(v) for v in item[0]))
                for item in lines
            ),
            reverse=True,
        )
        ignored = tuple(ignore_segments) if ignore_segments else ()

        # Continuous redness map R - max(G, B): a glowing 1D fishing line forms a sharp two-sided
        # ridge above BOTH perpendicular flanks, whereas smooth sunset sand isocontours and step
        # edges (shorelines, bridges, lanterns) have near-zero contrast on at least one side.
        b_ch = roi[:, :, 0].astype(np.int16)
        g_ch = roi[:, :, 1].astype(np.int16)
        r_ch = roi[:, :, 2].astype(np.int16)
        redness = r_ch - np.maximum(g_ch, b_ch)
        ys: np.ndarray | None = None
        xs: np.ndarray | None = None
        checked = 0

        for best_len, (x1, y1, x2, y2) in candidates:
            if best_len < 75.0 or checked >= 4:
                break
            global_seg = (rx + x1, ry + y1, rx + x2, ry + y2)
            if ignored and any(_segments_match_static_bg(global_seg, bg) for bg in ignored):
                continue
            checked += 1

            ux = (x2 - x1) / best_len
            uy = (y2 - y1) / best_len
            nx, ny = -uy, ux

            sample_count = 40
            thicknesses: list[int] = []
            ridges: list[float] = []
            hit_samples = 0
            flank_red_hits = 0
            for i in range(sample_count):
                t = (i + 0.5) / sample_count
                cx = x1 + (x2 - x1) * t
                cy = y1 + (y2 - y1) * t
                center_x, center_y = int(round(cx)), int(round(cy))
                if not (0 <= center_x < rw and 0 <= center_y < rh):
                    continue
                found_center = False
                center_red = -999
                peak_d = 0
                for d in (0, -1, 1, -2, 2):
                    px = int(round(cx + nx * d))
                    py = int(round(cy + ny * d))
                    if 0 <= px < rw and 0 <= py < rh:
                        rv = int(redness[py, px])
                        if rv > center_red:
                            center_red = rv
                            peak_d = d
                        if red_mask[py, px] > 0:
                            found_center = True
                if not found_center:
                    continue
                hit_samples += 1
                # Center thickness & flank sampling on the actual local redness peak (not the
                # straight Hough chord) so slight close-range curvature never pushes one flank
                # into the line's own glow halo.
                pcx = cx + nx * peak_d
                pcy = cy + ny * peak_d
                width = 1
                for step in range(1, 11):
                    px = int(round(pcx + nx * step))
                    py = int(round(pcy + ny * step))
                    if 0 <= px < rw and 0 <= py < rh and red_mask[py, px] > 0:
                        width += 1
                    else:
                        break
                for step in range(1, 11):
                    px = int(round(pcx - nx * step))
                    py = int(round(pcy - ny * step))
                    if 0 <= px < rw and 0 <= py < rh and red_mask[py, px] > 0:
                        width += 1
                    else:
                        break
                thicknesses.append(width)
                # Isolated thin fishing line has non-red water/background on both perpendicular flanks;
                # measure both binary flank occupancy and continuous two-sided redness ridge contrast.
                pos_flank: list[int] = []
                neg_flank: list[int] = []
                for d in (7, 9, 12):
                    px = int(round(pcx + nx * d))
                    py = int(round(pcy + ny * d))
                    if 0 <= px < rw and 0 <= py < rh:
                        if red_mask[py, px] > 0:
                            flank_red_hits += 1
                        pos_flank.append(int(redness[py, px]))
                    px = int(round(pcx - nx * d))
                    py = int(round(pcy - ny * d))
                    if 0 <= px < rw and 0 <= py < rh:
                        if red_mask[py, px] > 0:
                            flank_red_hits += 1
                        neg_flank.append(int(redness[py, px]))
                if pos_flank and neg_flank:
                    ridges.append(min(center_red - float(np.median(pos_flank)), center_red - float(np.median(neg_flank))))

            if hit_samples < 26 or not thicknesses or not ridges:
                continue
            median_thickness = float(np.median(thicknesses))
            if median_thickness > 6.5:
                continue
            if (flank_red_hits / max(1, hit_samples * 6)) > 0.18:
                continue
            if float(np.median(ridges)) < 45.0:
                continue

            if ys is None or xs is None:
                ys, xs = np.nonzero(red_mask)
            if xs.size == 0:
                return None
            dx = xs.astype(np.float32) - float(x1)
            dy = ys.astype(np.float32) - float(y1)
            proj = dx * ux + dy * uy
            perp = np.abs(dx * nx + dy * ny)
            near = (perp <= 6.0) & (proj >= 0.0) & (proj <= best_len)
            near_proj = proj[near]
            if near_proj.size < 25:
                continue

            bins = 9
            bin_idx = np.clip((near_proj / best_len * bins).astype(np.int32), 0, bins - 1)
            counts = np.bincount(bin_idx, minlength=bins)
            min_bin_px = 4 if best_len < 130.0 else 5
            min_active_bins = 6 if best_len < 130.0 else 4
            active_bins = int(np.sum(counts >= min_bin_px))
            if active_bins < min_active_bins:
                continue
            return global_seg
        return None

    @classmethod
    def has_red_line(
        cls,
        frame: np.ndarray,
        region: tuple[int, int, int, int] | None = None,
    ) -> bool:
        """Boolean wrapper around `detect_red_line`."""
        return cls.detect_red_line(frame, region=region) is not None

def is_idle_hud(vision: FishingVision, frame: np.ndarray | None) -> bool:
    """Return True when the bottom-right HUD shows the player is back in idle (not cast/reeling)."""
    if frame is None:
        return False
    if getattr(vision, "tool_tab_ready", False):
        is_vis = getattr(vision, "is_tool_visible", None)
        if callable(is_vis) and is_vis(frame):
            return True
    if getattr(vision, "rod_action_ready", False):
        is_eq = getattr(vision, "is_fishing_rod_equipped", None)
        if callable(is_eq) and is_eq(frame):
            return True
    return False


def normalize_frame(frame: np.ndarray) -> np.ndarray:
    """Resize BGR frame to MaaPetit 1280x720 reference."""
    if frame is None or frame.size == 0:
        raise ValueError("empty frame")
    h, w = frame.shape[:2]
    if (w, h) == REFERENCE_SIZE:
        return np.ascontiguousarray(frame[:, :, :3])
    shrink = w >= REFERENCE_SIZE[0] and h >= REFERENCE_SIZE[1]
    resized = cv2.resize(
        frame[:, :, :3],
        REFERENCE_SIZE,
        interpolation=cv2.INTER_AREA if shrink else cv2.INTER_LINEAR,
    )
    return np.ascontiguousarray(resized)


def load_bgr_path(path: str | Path) -> np.ndarray:
    raw = cv2.imdecode(np.fromfile(str(path), dtype=np.uint8), cv2.IMREAD_COLOR)
    if raw is None:
        raise FileNotFoundError(path)
    return normalize_frame(raw)
