import Clutter from 'gi://Clutter';
import Cogl from 'gi://Cogl';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {DockManager} from 'file:///usr/share/gnome-shell/extensions/ubuntu-dock@ubuntu.com/docking.js';

const LINK_DOCK_IFACE = `
<node>
  <interface name="com.shuraim.Link.Dock">
    <method name="StartCursorPush">
      <arg type="s" direction="in" name="socket_path"/>
      <arg type="s" direction="in" name="mode"/>
      <arg type="b" direction="out" name="ok"/>
    </method>
    <method name="StopCursorPush">
      <arg type="b" direction="out" name="ok"/>
    </method>
  </interface>
</node>`;

export default class IPadDock extends Extension {
    enable() {
        this.patched = new Map();
        this._strutActor = null;
        this._strutTracked = false;
        this._lastStrutGeom = null;
        this._watchedDock = null;
        this._dockBoxSignalId = 0;
        this._dockHeightSignalId = 0;
        this._monitorsSignalId = 0;
        this._fullscreenSignalId = 0;
        this._idleUpdateId = 0;

        this._cursorDbus = null;
        this._cursorBusOwnerId = 0;
        this._cursorSock = null;
        this._cursorAddr = null;
        this._cursorMode = 'extend';
        this._cursorTimerId = 0;
        this._cursorChangedId = 0;
        this._cursorPosId = 0;
        this._cursorVisId = 0;
        this._lastCursorKey = '';
        this._lastSpriteSig = '';

        this._monitorsSignalId = Main.layoutManager.connect(
            'monitors-changed', () => this._scheduleUpdate()
        );
        this._fullscreenSignalId = global.display.connect(
            'in-fullscreen-changed', () => this._scheduleUpdate()
        );

        this.timer = GLib.timeout_add_seconds(
            GLib.PRIORITY_DEFAULT, 1, () => {
                this.update();
                return GLib.SOURCE_CONTINUE;
            }
        );

        this._exportCursorDbus();
        this.update();
    }

    _exportCursorDbus() {
        if (this._cursorDbus)
            return;
        try {
            const impl = {
                StartCursorPush: (socketPath, mode) => this.StartCursorPush(socketPath, mode),
                StopCursorPush: () => this.StopCursorPush(),
            };
            this._cursorDbus = Gio.DBusExportedObject.wrapJSObject(LINK_DOCK_IFACE, impl);
            this._cursorDbus.export(Gio.DBus.session, '/com/shuraim/Link/Dock');
            this._cursorBusOwnerId = Gio.bus_own_name(
                Gio.BusType.SESSION,
                'com.shuraim.Link.Dock',
                Gio.BusNameOwnerFlags.ALLOW_REPLACEMENT | Gio.BusNameOwnerFlags.REPLACE,
                null,
                null,
                null
            );
        } catch (e) {
            console.error(`[iPadDock] Cursor D-Bus export failed: ${e}`);
        }
    }

    _sendCursorDatagram(line) {
        if (!this._cursorSock || !this._cursorAddr)
            return;
        try {
            const bytes = new TextEncoder().encode(line);
            this._cursorSock.send_to(this._cursorAddr, bytes, null);
        } catch (_e) {
            // Receiver closed or temporarily unavailable; harmless on datagram socket.
        }
    }

    _activeTargetMonitor() {
        const monitors = Main.layoutManager.monitors;
        const primary = Main.layoutManager.primaryMonitor;
        if (this._cursorMode === 'mirror')
            return primary || (monitors.length > 0 ? monitors[0] : null);
        const vIdx = this._findVirtualMonitorIndex(monitors, primary);
        return (vIdx >= 0 && vIdx < monitors.length) ? monitors[vIdx] : null;
    }

    _pushCursorPos(forceSprite = false) {
        if (!this._cursorSock || !this._cursorAddr)
            return;
        const tracker = Meta.CursorTracker.get_for_display(global.display);
        if (!tracker)
            return;
        const visible = tracker.get_pointer_visible();
        const mon = this._activeTargetMonitor();
        if (!visible || !mon || mon.width <= 0 || mon.height <= 0) {
            if (this._lastCursorKey !== 'off') {
                this._lastCursorKey = 'off';
                this._sendCursorDatagram('P -1 -1 0\n');
            }
            return;
        }
        const [coords, _mods] = tracker.get_pointer();
        const px = coords.x;
        const py = coords.y;
        const inside = (px >= mon.x && px < mon.x + mon.width && py >= mon.y && py < mon.y + mon.height);
        if (!inside) {
            if (this._lastCursorKey !== 'off') {
                this._lastCursorKey = 'off';
                this._sendCursorDatagram('P -1 -1 0\n');
            }
            return;
        }
        const nx = Math.max(0, Math.min(10000, Math.round(((px - mon.x) / mon.width) * 10000)));
        const ny = Math.max(0, Math.min(10000, Math.round(((py - mon.y) / mon.height) * 10000)));
        const key = `${nx},${ny}`;
        if (key !== this._lastCursorKey || forceSprite) {
            const wasOff = (this._lastCursorKey === '' || this._lastCursorKey === 'off');
            this._lastCursorKey = key;
            this._sendCursorDatagram(`P ${nx} ${ny} 1\n`);
            if (wasOff || forceSprite)
                this._pushCursorSprite();
        }
    }

    _pushCursorSprite() {
        if (!this._cursorSock || !this._cursorAddr)
            return;
        try {
            const tracker = Meta.CursorTracker.get_for_display(global.display);
            const sprite = tracker ? tracker.get_sprite() : null;
            if (!sprite)
                return;
            const w = sprite.get_width();
            const h = sprite.get_height();
            if (w <= 0 || h <= 0 || w > 256 || h > 256)
                return;
            const [hx, hy] = tracker.get_hot();
            const cscale = tracker.get_scale() || 1.0;
            const buf = new Uint8Array(w * h * 4);
            sprite.get_data(Cogl.PixelFormat.RGBA_8888, w * 4, buf);
            const sig = `${w}x${h}:${hx},${hy}:${cscale.toFixed(2)}:${buf[0]}-${buf[Math.floor(buf.length / 2)]}-${buf[buf.length - 1]}`;
            if (sig === this._lastSpriteSig)
                return;
            this._lastSpriteSig = sig;
            const b64 = GLib.base64_encode(buf);
            this._sendCursorDatagram(`I ${hx} ${hy} ${w} ${h} ${cscale.toFixed(3)} ${b64}\n`);
        } catch (_e) {
            // Sprite read may fail briefly mid-transition
        }
    }

    StartCursorPush(socketPath, mode) {
        const rtDir = GLib.get_user_runtime_dir();
        if (!socketPath || !socketPath.startsWith(`${rtDir}/`))
            return false;
        this.StopCursorPush();
        try {
            this._cursorSock = Gio.Socket.new(
                Gio.SocketFamily.UNIX,
                Gio.SocketType.DATAGRAM,
                Gio.SocketProtocol.DEFAULT
            );
            this._cursorSock.set_blocking(false);
            this._cursorAddr = Gio.UnixSocketAddress.new(socketPath);
            this._cursorMode = (mode === 'mirror') ? 'mirror' : 'extend';
            this._lastCursorKey = '';
            this._lastSpriteSig = '';

            const tracker = Meta.CursorTracker.get_for_display(global.display);
            if (tracker) {
                this._cursorPosId = tracker.connect('position-invalidated', () => this._pushCursorPos(false));
                this._cursorChangedId = tracker.connect('cursor-changed', () => {
                    this._lastSpriteSig = '';
                    this._pushCursorSprite();
                });
                this._cursorVisId = tracker.connect('visibility-changed', () => this._pushCursorPos(false));
            }
            this._cursorTimerId = GLib.timeout_add(GLib.PRIORITY_HIGH_IDLE, 16, () => {
                this._pushCursorPos(false);
                return GLib.SOURCE_CONTINUE;
            });
            this._pushCursorSprite();
            this._pushCursorPos(true);
            return true;
        } catch (e) {
            console.error(`[iPadDock] StartCursorPush error: ${e}`);
            this.StopCursorPush();
            return false;
        }
    }

    StopCursorPush() {
        const tracker = Meta.CursorTracker.get_for_display(global.display);
        if (tracker) {
            for (const sid of [this._cursorPosId, this._cursorChangedId, this._cursorVisId]) {
                if (sid) {
                    try {
                        tracker.disconnect(sid);
                    } catch (_e) {}
                }
            }
        }
        this._cursorPosId = 0;
        this._cursorChangedId = 0;
        this._cursorVisId = 0;
        if (this._cursorTimerId) {
            GLib.source_remove(this._cursorTimerId);
            this._cursorTimerId = 0;
        }
        if (this._cursorSock) {
            try {
                this._cursorSock.close();
            } catch (_e) {}
            this._cursorSock = null;
        }
        this._cursorAddr = null;
        this._lastCursorKey = '';
        this._lastSpriteSig = '';
        return true;
    }

    _scheduleUpdate() {
        if (this._idleUpdateId)
            return;
        this._idleUpdateId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._idleUpdateId = 0;
            this.update();
            return GLib.SOURCE_REMOVE;
        });
    }

    _findVirtualMonitorIndex(monitors, primary) {
        const mm = global.backend?.get_monitor_manager?.();
        if (mm && typeof mm.get_monitor_for_connector === 'function') {
            for (let i = 0; i < 4; i++) {
                const idx = mm.get_monitor_for_connector(`Meta-${i}`);
                if (idx >= 0 && idx < monitors.length) {
                    const mon = monitors[idx];
                    if (mon && (!primary || mon.index !== primary.index))
                        return idx;
                }
            }
            return -1;
        }
        if (monitors.length === 2 && primary) {
            for (const m of monitors) {
                if (m && m.index !== primary.index && m.x < primary.x)
                    return m.index;
            }
        }
        return -1;
    }

    _detachDockWatch() {
        if (this._watchedDock) {
            if (this._dockBoxSignalId && this._watchedDock._box) {
                try {
                    this._watchedDock._box.disconnect(this._dockBoxSignalId);
                } catch (_e) {}
            }
            if (this._dockHeightSignalId) {
                try {
                    this._watchedDock.disconnect(this._dockHeightSignalId);
                } catch (_e) {}
            }
        }
        this._watchedDock = null;
        this._dockBoxSignalId = 0;
        this._dockHeightSignalId = 0;
    }

    _attachDockWatch(dock) {
        if (this._watchedDock === dock)
            return;
        this._detachDockWatch();
        if (!dock)
            return;
        this._watchedDock = dock;
        if (dock._box) {
            this._dockBoxSignalId = dock._box.connect(
                'notify::allocation', () => this._scheduleUpdate()
            );
        }
        this._dockHeightSignalId = dock.connect(
            'notify::height', () => this._scheduleUpdate()
        );
    }

    _restorePatchedDock(dock, docks) {
        const original = this.patched.get(dock);
        this.patched.delete(dock);
        if (original && docks.includes(dock)) {
            dock._animateOut = original;
            dock._updateDashVisibility();
        }
    }

    _clearStrut() {
        this._lastStrutGeom = null;
        if (!this._strutActor)
            return;
        if (this._strutTracked) {
            try {
                Main.layoutManager.removeChrome(this._strutActor);
            } catch (_e) {
                try {
                    Main.layoutManager.untrackChrome(this._strutActor);
                } catch (_e2) {}
            }
            this._strutTracked = false;
        }
        try {
            this._strutActor.destroy();
        } catch (_e) {}
        this._strutActor = null;
        Main.layoutManager._queueUpdateRegions();
    }

    _computeStrutRect(dock, m) {
        const pos = dock.position;
        const maxBottomReserve = Math.floor(m.height * 0.35);
        const maxSideReserve = Math.floor(m.width * 0.25);

        const [boxWpx, boxHpx] = dock._box
            ? dock._box.get_transformed_size()
            : [0, 0];
        const [boxX, boxY] = dock._box
            ? dock._box.get_transformed_position()
            : [0, 0];

        if (pos === St.Side.BOTTOM || pos === undefined) {
            let reserve = Math.max(Math.ceil(dock.height || 0), Math.ceil(boxHpx || 0));
            if (Number.isFinite(boxY) && boxY > m.y && boxY < m.y + m.height) {
                const fromEdge = Math.ceil((m.y + m.height) - boxY);
                if (fromEdge >= 24 && fromEdge <= maxBottomReserve)
                    reserve = Math.max(reserve, fromEdge);
            }
            reserve = Math.max(0, Math.min(maxBottomReserve, reserve));
            if (reserve <= 0)
                return null;
            return {x: m.x, y: m.y + m.height - reserve, width: m.width, height: reserve};
        }

        if (pos === St.Side.TOP) {
            let reserve = Math.max(Math.ceil(dock.height || 0), Math.ceil(boxHpx || 0));
            if (Number.isFinite(boxY) && Number.isFinite(boxHpx) && boxY >= m.y && boxY + boxHpx < m.y + m.height) {
                const fromEdge = Math.ceil((boxY + boxHpx) - m.y);
                if (fromEdge >= 24 && fromEdge <= maxBottomReserve)
                    reserve = Math.max(reserve, fromEdge);
            }
            reserve = Math.max(0, Math.min(maxBottomReserve, reserve));
            if (reserve <= 0)
                return null;
            return {x: m.x, y: m.y, width: m.width, height: reserve};
        }

        if (pos === St.Side.LEFT) {
            let reserve = Math.max(Math.ceil(dock.width || 0), Math.ceil(boxWpx || 0));
            if (Number.isFinite(boxX) && Number.isFinite(boxWpx) && boxX >= m.x && boxX + boxWpx < m.x + m.width) {
                const fromEdge = Math.ceil((boxX + boxWpx) - m.x);
                if (fromEdge >= 24 && fromEdge <= maxSideReserve)
                    reserve = Math.max(reserve, fromEdge);
            }
            reserve = Math.max(0, Math.min(maxSideReserve, reserve));
            if (reserve <= 0)
                return null;
            return {x: m.x, y: m.y, width: reserve, height: m.height};
        }

        if (pos === St.Side.RIGHT) {
            let reserve = Math.max(Math.ceil(dock.width || 0), Math.ceil(boxWpx || 0));
            if (Number.isFinite(boxX) && boxX > m.x && boxX < m.x + m.width) {
                const fromEdge = Math.ceil((m.x + m.width) - boxX);
                if (fromEdge >= 24 && fromEdge <= maxSideReserve)
                    reserve = Math.max(reserve, fromEdge);
            }
            reserve = Math.max(0, Math.min(maxSideReserve, reserve));
            if (reserve <= 0)
                return null;
            return {x: m.x + m.width - reserve, y: m.y, width: reserve, height: m.height};
        }

        return null;
    }

    _applyStrut(rect) {
        if (!rect || rect.width <= 0 || rect.height <= 0) {
            this._clearStrut();
            return;
        }
        const g = this._lastStrutGeom;
        if (this._strutActor && this._strutTracked && g &&
            g.x === rect.x && g.y === rect.y && g.width === rect.width && g.height === rect.height) {
            return;
        }

        if (!this._strutActor) {
            this._strutActor = new Clutter.Actor({
                name: 'link-ipad-dock-strut',
                reactive: false,
                opacity: 0,
            });
        }
        this._strutActor.set_position(rect.x, rect.y);
        this._strutActor.set_size(rect.width, rect.height);
        if (!this._strutTracked) {
            Main.layoutManager.addChrome(this._strutActor, {
                affectsStruts: true,
                affectsInputRegion: false,
                trackFullscreen: false,
            });
            this._strutTracked = true;
        }
        this._lastStrutGeom = {x: rect.x, y: rect.y, width: rect.width, height: rect.height};
        Main.layoutManager._queueUpdateRegions();
    }

    update() {
        try {
            if (!DockManager.getDefault())
                return;

            const docks = DockManager.allDocks;
            const monitors = Main.layoutManager.monitors;
            const primary = Main.layoutManager.primaryMonitor;
            const virtualIdx = this._findVirtualMonitorIndex(monitors, primary);

            for (const dock of Array.from(this.patched.keys())) {
                if (!docks.includes(dock)) {
                    this.patched.delete(dock);
                    continue;
                }
                const mon = monitors[dock.monitorIndex];
                if (virtualIdx < 0 || dock.monitorIndex !== virtualIdx || !mon || mon.inFullscreen) {
                    this._restorePatchedDock(dock, docks);
                }
            }

            if (virtualIdx < 0) {
                this._detachDockWatch();
                this._clearStrut();
                return;
            }

            const virtualMon = monitors[virtualIdx];
            const virtualDock = docks.find(d => d.monitorIndex === virtualIdx);
            if (!virtualMon || !virtualDock) {
                this._detachDockWatch();
                this._clearStrut();
                return;
            }

            this._attachDockWatch(virtualDock);

            // Genuine fullscreen windows occupy the entire Meta-* monitor unobstructed
            if (virtualMon.inFullscreen) {
                this._clearStrut();
                if (this.patched.has(virtualDock))
                    this._restorePatchedDock(virtualDock, docks);
                return;
            }

            if (!this.patched.has(virtualDock)) {
                this.patched.set(virtualDock, virtualDock._animateOut);
                virtualDock._animateOut = function () {
                    this._delayedHide = false;
                };
                virtualDock._removeAnimations();
                virtualDock._animateIn(0, 0);
            }

            const rect = this._computeStrutRect(virtualDock, virtualMon);
            this._applyStrut(rect);
        } catch (e) {
            console.error(`[iPadDock] ${e}`);
        }
    }

    disable() {
        this.StopCursorPush();
        if (this._cursorDbus) {
            try {
                this._cursorDbus.unexport();
            } catch (_e) {}
            this._cursorDbus = null;
        }
        if (this._cursorBusOwnerId) {
            try {
                Gio.bus_unown_name(this._cursorBusOwnerId);
            } catch (_e) {}
            this._cursorBusOwnerId = 0;
        }
        if (this.timer) {
            GLib.source_remove(this.timer);
            this.timer = 0;
        }
        if (this._idleUpdateId) {
            GLib.source_remove(this._idleUpdateId);
            this._idleUpdateId = 0;
        }
        if (this._monitorsSignalId) {
            Main.layoutManager.disconnect(this._monitorsSignalId);
            this._monitorsSignalId = 0;
        }
        if (this._fullscreenSignalId) {
            global.display.disconnect(this._fullscreenSignalId);
            this._fullscreenSignalId = 0;
        }

        this._detachDockWatch();
        this._clearStrut();

        const docks = DockManager.getDefault() ? DockManager.allDocks : [];
        for (const dock of Array.from(this.patched.keys())) {
            this._restorePatchedDock(dock, docks);
        }
        this.patched.clear();
    }
}
