# INPUT: shared brand compiler, Wine SDL view and NX LÖVE adapter
# OUTPUT: one-shot presentation and fallback regressions
# POS: isolated tests without a game, display or prepared runtime
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[1]


def load(name, source):
    spec = importlib.util.spec_from_file_location(name, ROOT / source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


brand = load('brand', '_kit/pack/startup_brand.py')


class BrandTests(unittest.TestCase):
    def test_common_frame_and_distinct_loader_names(self):
        frames = [brand.render(name) for name in brand.LABELS]
        self.assertEqual(len(set(frames)), 3)
        for frame in frames:
            self.assertEqual(len(frame), 480 * 480 * 4)
            self.assertEqual(frame[3::4], bytes([255]) * (480 * 480))
            self.assertEqual(frame[:320 * 480 * 4], frames[0][:320 * 480 * 4])
            self.assertIn(bytes([235, 230, 250, 255]), frame)
            self.assertIn(bytes([143, 153, 173, 255]), frame)

    def test_wine_capture_and_cleanup(self):
        wine = load('wine', 'ports/wine-loongos/src/wine_ui.py')
        with tempfile.TemporaryDirectory() as tmp:
            wine.__file__ = str(Path(tmp) / 'wine_ui.py')
            sdl = Mock()
            sdl.SDL_RenderCopy.return_value = sdl.SDL_RenderReadPixels.return_value = 0
            view = wine.LibraryView(sdl, None, 1, 640, 480, None)
            self.assertFalse(view.startup_brand())
            tile = Path(tmp) / 'startup.rgba'
            tile.write_bytes(b'short')
            self.assertFalse(view.startup_brand())
            tile.write_bytes(brand.render('wine'))
            card = view.progress('game', 'loading', game=True, capture=True)
            self.assertEqual(len(card), 640 * 480 * 4)
            sdl.SDL_RenderPresent.assert_called_once()
            sdl.SDL_FreeSurface.assert_called_once()
            sdl.SDL_DestroyTexture.assert_called_once()
            rect = sdl.SDL_RenderCopy.call_args.args[-1]._obj
            self.assertEqual((rect.x, rect.y, rect.w, rect.h), (80, 0, 480, 480))

    def test_nx_handoff(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('requires Lua UI test environment')
        lua = LuaRuntime()
        lua.globals().module = str(brand.ASSETS / 'startup_brand.lua')
        lua.execute("""
            local count=0
            local function noop() end
            local g={getDimensions=function() return 1280,720 end, newImage=function() return {release=noop} end,
                push=noop, pop=noop, origin=noop, setScissor=noop, setColor=noop, clear=noop,
                draw=function(_,x,y,_,sx,sy) assert(x==280 and y==0 and sx==1.5 and sy==1.5) end,
                present=function() count=count+1 end}
            love={graphics=g, filesystem={read=function() return string.rep('a',480*480*4) end},
                image={newImageData=function() return {release=noop,getPixel=noop} end}, data={newByteData=noop}}
            local show=dofile(module)
            show()
            love.filesystem.read=function() return nil end
            show()
            assert(count==1)
        """)
