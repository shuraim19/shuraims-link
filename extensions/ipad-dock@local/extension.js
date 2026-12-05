import GLib from 'gi://GLib';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {DockManager} from 'file:///usr/share/gnome-shell/extensions/ubuntu-dock@ubuntu.com/docking.js';

export default class IPadDock extends Extension {
    enable() {
        this.patched = new Map();

        this.timer = GLib.timeout_add_seconds(
            GLib.PRIORITY_DEFAULT, 1, () => {
                this.update();
                return GLib.SOURCE_CONTINUE;
            }
        );

        this.update();
    }

    update() {
        try {
            if (!DockManager.getDefault())
                return;

            const docks = DockManager.allDocks;
            const monitors = Main.layoutManager.monitors;
            const primary = Main.layoutManager.primaryMonitor;

            for (const [dock, original] of this.patched) {
                if (!docks.includes(dock)) {
                    this.patched.delete(dock);
                    continue;
                }

                const m = monitors[dock.monitorIndex];

                if (monitors.length !== 2 ||
                    !m || !primary || m.x >= primary.x) {
                    dock._animateOut = original;
                    dock._updateDashVisibility();
                    this.patched.delete(dock);
                }
            }

            if (monitors.length !== 2 || !primary)
                return;

            for (const dock of docks) {
                const m = monitors[dock.monitorIndex];

                if (!m || m.x >= primary.x ||
                    this.patched.has(dock))
                    continue;

                this.patched.set(dock, dock._animateOut);

                dock._animateOut = function () {
                    this._delayedHide = false;
                };

                dock._removeAnimations();
                dock._animateIn(0, 0);
            }
        } catch (e) {
            console.error(`[iPadDock] ${e}`);
        }
    }

    disable() {
        if (this.timer)
            GLib.source_remove(this.timer);

        const docks = DockManager.getDefault()
            ? DockManager.allDocks : [];

        for (const [dock, original] of this.patched) {
            if (docks.includes(dock)) {
                dock._animateOut = original;
                dock._updateDashVisibility();
            }
        }

        this.patched.clear();
    }
}
