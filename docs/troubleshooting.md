# Troubleshooting

- Run `ipad doctor`, `ipad status` and `ipad logs`.
- Verify that exactly one iOS device is connected and trusted. Open the receiver in the foreground.
- If the old iPad service is running, do not start a second engine. Stop it only during a deliberate migration test.
- Use `ipad layout off` and GNOME Display Settings if automatic arrangement is unsuitable.
- Try `ipad config 30 50` followed by `ipad restart` for a lower streaming load.
- If a port is already in use, inspect the process before stopping anything. Never indiscriminately kill iproxy instances.
- If the virtual display fails after logout, reopen the app and run `ipad start` in a GNOME Wayland session.
