{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  fetchurl,
  python3,
  makeWrapper,
  wrapGAppsHook3,
  gobject-introspection,
  gtk3,
  glib,
  ibus,
  gsettings-desktop-schemas,
  enableTouchpad ? true,
  gdkBackend ? "x11",
}:
let
  python = python3.withPackages (ps: with ps; [
    pygobject3
    pycairo
    numpy
    onnxruntime
  ] ++ lib.optionals enableTouchpad [ evdev pyudev ]);

  model = fetchurl {
    url = "https://huggingface.co/PaddlePaddle/PP-OCRv6_small_rec_onnx/resolve/main/inference.onnx";
    hash = "sha256-VDX9dHyeDv4VqW0LN41b0VfpSS7Y/YDt8I8w0C+iRjQ=";
  };
  dictionary = fetchurl {
    url = "https://raw.githubusercontent.com/PaddlePaddle/PaddleOCR/main/ppocr/utils/dict/ppocrv6_dict.txt";
    hash = "sha256-tfK/4r3ZRIQp4+grUceJd12bQvJAPQgrAGYut35AHF0=";
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "ibus-handwrite-chinese";
  version = "0.6.0";

  src = fetchFromGitHub {
    owner = "ai-space-lab";
    repo = "ibus-handwrite-chinese";
    rev = "v${finalAttrs.version}";
    hash = "sha256-9OzaQkQ780iEF36fVI4lpL1M1HdB5qjlTKcvWtxDQjs="; # Replace with the hash reported by nix build.
  };

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook3
    gobject-introspection
  ];
  buildInputs = [ gtk3 glib ibus gsettings-desktop-schemas ];
  dontConfigure = true;
  dontBuild = true;
  dontWrapGApps = true;

  postPatch = ''
    ${python3}/bin/python3 - <<'PY'
    from pathlib import Path

    def replace_once(text, old, new):
        if text.count(old) != 1:
            raise RuntimeError(f"Unexpected upstream source: {old!r}")
        return text.replace(old, new, 1)

    p = Path("src/handwrite_evdev.py")
    s = p.read_text()
    s = replace_once(s, "import evdev\n", "import evdev\nimport pyudev\n")
    # Select only devices classified by udev as touchpads. Never grab a
    # touchscreen or stylus, even if the user can open its event node.
    start = s.index("        devices = []\n", s.index("    def start(self):"))
    end = s.index("        if not self.device:", start)
    s = s[:start] + """        context = pyudev.Context()
            for path in evdev.list_devices():
                device = None
                try:
                    props = pyudev.Devices.from_device_file(context, path).properties
                    if props.get("ID_INPUT_TOUCHPAD") != "1":
                        continue
                    if any(props.get(k) == "1" for k in (
                        "ID_INPUT_TOUCHSCREEN", "ID_INPUT_TABLET", "ID_INPUT_TABLET_PAD"
                    )):
                        continue
                    device = evdev.InputDevice(path)
                    if ecodes.INPUT_PROP_DIRECT in device.input_props():
                        continue
                    caps = device.capabilities(absinfo=False)
                    keys = caps.get(ecodes.EV_KEY, [])
                    axes = caps.get(ecodes.EV_ABS, [])
                    has_touch = (ecodes.BTN_TOUCH in keys or
                                 ecodes.ABS_MT_TRACKING_ID in axes)
                    has_pos = ((ecodes.ABS_X in axes and ecodes.ABS_Y in axes) or
                               (ecodes.ABS_MT_POSITION_X in axes and
                                ecodes.ABS_MT_POSITION_Y in axes))
                    if has_touch and has_pos:
                        self.device = device
                        break
                except (OSError, ValueError, pyudev.DeviceNotFoundError):
                    continue
                finally:
                    if device is not None and device is not self.device:
                        device.close()
    """ + s[end:]
    s = replace_once(s,
        "                            self._state = _STATE_SWIPE\n                            self._saved_stroke",
        '                            self._idle(self.callbacks.get("on_stroke_cancel", lambda: None))\n'
        "                            self._state = _STATE_SWIPE\n                            self._saved_stroke")
    s = replace_once(s,
        "                    elif active == 0:\n                        self._ungrab()",
        '                    elif active == 0:\n'
        '                        if self._state != _STATE_IDLE:\n'
        '                            self._idle(self.callbacks.get("on_stroke_cancel", lambda: None))\n'
        '                        self._ungrab()')
    p.write_text(s)

    p = Path("src/ibus-engine-handwrite-chinese")
    s = p.read_text()
    # Remove the legacy bcm5974 probe, which opens unrelated input nodes.
    start = s.index("# Hack: test the import and device access immediately")
    end = s.index("class JsonFormatter", start)
    s = s[:start] + s[end:]

    s = replace_once(s, '        self.darea.connect("draw", self.on_draw)', """        self.darea.add_events(Gdk.EventMask.TOUCH_MASK)
            self.darea.connect("touch-event", self.on_touch)
            self._touch_sequence = None
            self._stroke_source = None
            self.darea.connect("draw", self.on_draw)""")

    s = replace_once(s,
        "            'on_stroke_begin': self.on_trackpad_begin,",
        "            'on_stroke_cancel': self.on_trackpad_cancel,\n"
        "            'on_stroke_begin': self.on_trackpad_begin,")
    s = replace_once(s, "    def on_trackpad_begin(self, frac_x, frac_y):\n", """    def on_trackpad_cancel(self):
            if self._stroke_source == "trackpad":
                self._cancel_input_stroke()
                self._restore_cursor()

        def on_trackpad_begin(self, frac_x, frac_y):
    """)

    # Do not mix points from different devices into a single stroke.
    s = replace_once(s, "    def on_trackpad_begin(self, frac_x, frac_y):\n", """    def on_trackpad_begin(self, frac_x, frac_y):
            if self._state != 0 or self._stroke_source is not None:
                return
            self._stroke_source = "trackpad"
    """)
    s = replace_once(s, "    def on_trackpad_point(self, frac_x, frac_y):\n", """    def on_trackpad_point(self, frac_x, frac_y):
            if self._stroke_source != "trackpad":
                return
    """)
    s = replace_once(s, "    def on_trackpad_end(self, points_frac):\n", """    def on_trackpad_end(self, points_frac):
            if self._stroke_source != "trackpad":
                return
            self._stroke_source = None
    """)
    for signature in (
        "on_trackpad_tap(self, x_frac)",
        "on_trackpad_swipe_left(self, pages=1)",
        "on_trackpad_swipe_right(self, pages=1)",
        "on_trackpad_candidate_highlight(self, x_frac)",
        "on_trackpad_candidate_select(self, x_frac)",
    ):
        header = "    def " + signature + ":\n"
        # Candidate selection signature may vary; fail rather than silently
        # skip a required patch for the pinned version.
        s = replace_once(s, header, header +
            '        if self._stroke_source in ("touch", "pointer"):\n'
            '            return\n')

    for signature in ("_do_reset(self)", "_do_disable(self)", "_do_clear_strokes(self)"):
        header = "    def " + signature + ":\n"
        s = replace_once(s, header, header + "        self._cancel_input_stroke()\n")
    s = replace_once(s, "            self._state = 1\n            self.stop_trackpad()", "            self._state = 1\n            self._cancel_input_stroke()\n            self.stop_trackpad()")

    # Preserve mouse and pen-tip pointer input; add native single-contact GTK
    # touch events. Both paths feed the same recognizer, in widget coordinates.
    start = s.index("    def on_btn_down(self, w, ev):")
    end = s.index("    def on_draw(self, w, cr):", start)
    s = s[:start] + """    def _cancel_input_stroke(self):
            self._touch_sequence = None
            self._stroke_source = None
            self.drawing = False
            self.cur_stroke = []
            self.darea.queue_draw()

        def _begin_direct_stroke(self, source, x, y):
            if self._state != 0 or self._stroke_source is not None:
                return False
            self._stroke_source = source
            self.drawing = True
            self.cur_stroke = [(x, y)]
            return True

        def _finish_direct_stroke(self, x, y):
            points = self.cur_stroke + [(x, y)]
            self._cancel_input_stroke()
            self.strokes.append(points)
            self.engine.recognizer.add_stroke(points)
            self.engine._has_drawn = True
            self.pix = None
            self.queue_draw()
            self.engine.update_candidates()

        def on_touch(self, w, ev):
            seq = ev.get_event_sequence()
            kind = ev.type
            if kind == Gdk.EventType.TOUCH_CANCEL:
                if self._stroke_source == "touch" and seq == self._touch_sequence:
                    self._cancel_input_stroke()
                return True
            ok, x, y = ev.get_coords()
            if not ok:
                if kind == Gdk.EventType.TOUCH_END and seq == self._touch_sequence:
                    self._cancel_input_stroke()
                return True
            if kind == Gdk.EventType.TOUCH_BEGIN:
                if self._state == 1:
                    self.on_window_click(w, ev)
                elif self._begin_direct_stroke("touch", x, y):
                    self._touch_sequence = seq
            elif self._stroke_source == "touch" and seq == self._touch_sequence:
                if kind == Gdk.EventType.TOUCH_UPDATE:
                    self.cur_stroke.append((x, y))
                    self._throttle_redraw()
                elif kind == Gdk.EventType.TOUCH_END:
                    self._finish_direct_stroke(x, y)
            return True

        def on_btn_down(self, w, ev):
            if ev.button != 1:
                return False
            if self._state == 1:
                return False
            self._begin_direct_stroke("pointer", ev.x, ev.y)
            return True

        def on_move(self, w, ev):
            if self._stroke_source == "pointer" and (ev.state & Gdk.ModifierType.BUTTON1_MASK):
                self.cur_stroke.append((ev.x, ev.y))
                self._throttle_redraw()
            return False

        def on_btn_up(self, w, ev):
            if ev.button == 1 and self._stroke_source == "pointer":
                self._finish_direct_stroke(ev.x, ev.y)
                return True
            return False

    """ + s[end:]
    p.write_text(s)

    # Candidate navigation accessible without raw touchpad gestures.
    p = Path("src/ibus-engine-handwrite-chinese")
    s = p.read_text()
    s = replace_once(s, '        vbox.pack_start(top_bar, False, False, 0)', """        self.prev_page_btn = Gtk.Button(label="‹")
            self.next_page_btn = Gtk.Button(label="›")
            self.page_label = Gtk.Label(label="0/0")
            for btn, delta, tooltip in (
                (self.prev_page_btn, -1, "Previous candidate page"),
                (self.next_page_btn, 1, "Next candidate page"),
            ):
                btn.set_can_focus(False)
                btn.set_size_request(40 * self._scale, 32 * self._scale)
                btn.set_sensitive(False)
                btn.set_tooltip_text(tooltip)
                btn.connect("clicked", lambda b, d=delta: self._change_candidate_page(d))
            top_bar.pack_start(self.prev_page_btn, False, False, 0)
            top_bar.pack_start(self.page_label, False, False, 4)
            top_bar.pack_start(self.next_page_btn, False, False, 0)
            vbox.pack_start(top_bar, False, False, 0)""")
    s = replace_once(s, '    def show_candidates(self, results):\n', """    def _change_candidate_page(self, delta):
            if self._state != 0 or self.engine is None or self._stroke_source is not None:
                return False
            results = self.engine.last_results
            if not results:
                return False
            self._cancel_momentum()
            last = (len(results) - 1) // self._page_size
            self._cand_page = max(0, min(last, self._cand_page + delta))
            self.show_candidates(results)
            return True
    
        def show_candidates(self, results):
            self._update_page_controls(results)
    """)
    s = replace_once(s, '    def _pixel_coords(self, frac_x, frac_y):\n', """    def _update_page_controls(self, results):
            total = len(results)
            count = (total + self._page_size - 1) // self._page_size
            page = max(0, min(self._cand_page, count - 1))
            self.prev_page_btn.set_sensitive(total > 0 and page > 0)
            self.next_page_btn.set_sensitive(total > 0 and page + 1 < count)
            self.page_label.set_text(f"{page + 1 if count else 0}/{count}")
    
        def _pixel_coords(self, frac_x, frac_y):
    """)
    s = replace_once(s, '        action = handwrite_shortcuts.lookup_action(name)\n', """        action = handwrite_shortcuts.lookup_action(name)
            if action in ("page_up", "page_down"):
                return self._change_candidate_page(-1 if action == "page_up" else 1)
    """)
    s = replace_once(s, '        # Only intercept Backspace/Enter when actively writing (state 0)\n', """        if action in ("page_up", "page_down") and self.win and self.win.get_visible():
                if self.win._change_candidate_page(-1 if action == "page_up" else 1):
                    return True
            # Only intercept Backspace/Enter when actively writing (state 0)
    """)
    p.write_text(s)
    
    # Do not interpret the first lifted contact as a completed one-finger stroke
    # during a two-finger swipe. Keep the grab until both contacts are up.
    p = Path("src/handwrite_evdev.py")
    s = p.read_text()
    s = replace_once(s, '                        elif event.value < 0 and self._state != _STATE_IDLE:', '                        elif event.value < 0 and self._state not in (_STATE_IDLE, _STATE_SWIPE):')
    s = replace_once(s, '                        elif event.value == 0:\n                            self._ungrab()', '                        elif event.value == 0 and self._state != _STATE_SWIPE:\n                            self._ungrab()')
    s = replace_once(s, '                                self._swipe_acc = 0\n                                self._swipe_velocities = []', '                                self._saved_stroke = []\n                                self._swipe_acc = 0\n                                self._swipe_velocities = []')
    # After a real swipe, ignore the remaining contact until the last finger lifts.
    start = s.index('                            else:\n                                self._state = _STATE_IDLE', s.index('if self._saved_stroke and time.time()'))
    end = s.index('                        elif self._state == _STATE_IDLE and self._pending:', start)
    s = s[:start] + '                            else:\n                                continue\n' + s[end:]
    p.write_text(s)
    
    # GNOME Wayland: ask the compositor to move the toplevel window.
    p = Path("src/ibus-engine-handwrite-chinese")
    s = p.read_text()
    start = s.index("    def on_drag_begin(self, widget, ev):")
    end = s.index("    def destroy(self):", start)
    s = s[:start] + "\n".join([
        "    def on_drag_begin(self, widget, ev):",
        "        if ev.button != 1:",
        "            return False",
        "        self.begin_move_drag(ev.button, int(ev.x_root), int(ev.y_root), ev.time)",
        "        return True",
        "",
        "    def on_drag_end(self, widget, ev):",
        "        return False",
        "",
        "    def on_drag_move(self, widget, ev):",
        "        return False",
        "",
        "",
    ]) + s[end:]

    # IBus must retain the application's input context. Do not treat the
    # deliberately non-focused handwriting panel as a lost input context.
    s = replace_once(s, '    def on_focus_out_event(self, widget, event):\n',
        '    def on_focus_out_event(self, widget, event):\n'
        '        if isinstance(self.engine, HandwriteEngine):\n'
        '            return False\n')
    # Give recognition results the same priority as normal main-loop work.
    s = replace_once(s, 'GLib.idle_add(callback, results)',
        'GLib.idle_add(callback, results, priority=GLib.PRIORITY_DEFAULT)')
    p.write_text(s)

    p = Path("src/handwrite_evdev.py")
    s = p.read_text()
    s = replace_once(s, '            GLib.idle_add(fn, *args)',
        '            def dispatch():\n'
        '                if self.running:\n'
        '                    fn(*args)\n'
        '                return False\n'
        '            GLib.idle_add(dispatch, priority=GLib.PRIORITY_DEFAULT)')
    p.write_text(s)

    # Avoid requesting window activation in real IBus mode. Keep the
    # standalone --test window focusable. XWayland supports X11 focus hints.
    p = Path("src/ibus-engine-handwrite-chinese")
    s = p.read_text()
    s = replace_once(s, "        self.set_accept_focus(False)\n",
        "        self.set_accept_focus(False)\n"
        "        self.set_focus_on_map(False)\n")
    s = replace_once(s, "        self.win.present()\n",
        "        # Do not activate the handwriting panel.\n")
    s = replace_once(s, "            self.present()\n",
        "            if not isinstance(self.engine, HandwriteEngine):\n"
        "                self.present()\n")
    # Log the commit path without recording the selected text.
    start = s.index("class HandwriteEngine(")
    end = s.index("class TestCommitEngine:", start)
    engine = s[start:end]
    old = "            self.commit_text(IBus.Text.new_from_string(char))\n"
    if engine.count(old) != 2:
        raise RuntimeError("Unexpected IBus commit paths")
    engine = engine.replace(old,
        '            self._write_log(f"commit_text: focused={self._focused_since_enable} state={self.win._state if self.win else None} engine={id(self)}")\n'
        '            self.commit_text(IBus.Text.new_from_string(char))\n'
        '            self._write_log("commit_text: returned")\n')
    s = s[:start] + engine + s[end:]
    p.write_text(s)

    # Keep the handwriting panel stationary while the text cursor moves.
    # Save the last position before hiding, and restore it on reactivation.
    p = Path("src/ibus-engine-handwrite-chinese")
    s = p.read_text()
    s = replace_once(s,
        '        if self.win and self.win.get_visible() and (x > 0 or y > 0):\n'
        '            self._position_window()\n',
        '        # Cursor updates must not reposition the floating panel.\n')
    s = replace_once(s,
        '        self.win.show_all()\n'
        '        self._position_window()\n',
        '        saved = getattr(self.win, "_saved_panel_position", None)\n'
        '        self.win.show_all()\n'
        '        if saved is None:\n'
        '            self._position_window()\n'
        '        else:\n'
        '            self.win.move(*saved)\n')
    s = replace_once(s, '        self.hide()\n',
        '        if self.get_mapped():\n'
        '            self._saved_panel_position = self.get_position()\n'
        '        self.hide()\n')
    s = replace_once(s, '            self.win.hide()\n',
        '            if self.win.get_mapped():\n'
        '                self.win._saved_panel_position = self.win.get_position()\n'
        '            self.win.hide()\n')
    p.write_text(s)

    # Check syntax during the build, without importing GTK or opening devices.
    for p in [Path("src/ibus-engine-handwrite-chinese"), *Path("src").glob("*.py")]:
        compile(p.read_text(), str(p), "exec")
    PY
  '' + lib.optionalString (!enableTouchpad) ''
    rm src/handwrite_evdev.py
  '';

  installPhase = ''
    runHook preInstall
    appDir="$out/share/ibus-handwrite-chinese"
    mkdir -p "$out/bin" "$appDir/models"
    install -m644 src/*.py src/ibus-engine-handwrite-chinese VERSION "$appDir/"
    install -m644 ${model} "$appDir/models/ppocrv6_small_rec.onnx"
    install -m644 ${dictionary} "$appDir/models/dict_v6.txt"
    install -m644 models/checksums.sha256 "$appDir/models/"
    install -Dm644 icons/handwrite-chinese.svg "$appDir/icons/handwrite-chinese.svg"
    install -Dm644 xml/handwrite-chinese.xml "$out/share/ibus/component/handwrite-chinese.xml"

    substituteInPlace "$out/share/ibus/component/handwrite-chinese.xml" \
      --replace-fail /usr/local/bin/ibus-engine-handwrite-chinese "$out/bin/ibus-engine-handwrite-chinese" \
      --replace-fail /usr/local/share/ibus-handwrite-chinese "$appDir"

    substituteInPlace "$appDir/handwrite_model_download.py" \
      --replace-fail '"..",' '".",'

    runHook postInstall
  '' + lib.optionalString enableTouchpad ''
    mkdir -p "$out/lib/udev/rules.d"
    cat > "$out/lib/udev/rules.d/70-ibus-handwrite-chinese.rules" <<'EOF'
    SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_INPUT_TOUCHPAD}=="1", TAG+="uaccess"
    EOF
  '';

  preFixup = ''
    appDir="$out/share/ibus-handwrite-chinese"
    makeWrapper ${python}/bin/python3 "$out/bin/ibus-engine-handwrite-chinese" \
      "''${gappsWrapperArgs[@]}" \
      --add-flags "$appDir/ibus-engine-handwrite-chinese" \
      --prefix PATH : ${lib.makeBinPath [ glib ]} \
      --set IBUS_HANDWRITE_PPOCR_MODEL small \
      --set IBUS_HANDWRITE_PPOCR_MODEL_PATH "$appDir/models/ppocrv6_small_rec.onnx" \
      --set IBUS_HANDWRITE_PPOCR_DICT_PATH "$appDir/models/dict_v6.txt" \
      --set IBUS_HANDWRITE_DOWNLOAD_PATH "$appDir/models" \
      --set GDK_BACKEND ${lib.escapeShellArg gdkBackend} \
      --set IBUS_HANDWRITE_AUTO_DOWNLOAD false
  '';

  meta = {
    description = "Chinese handwriting input for IBus using touchpad, touchscreen and pen";
    homepage = "https://github.com/ai-space-lab/ibus-handwrite-chinese";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
    mainProgram = "ibus-engine-handwrite-chinese";
    isIbusEngine = true;
  };
})
