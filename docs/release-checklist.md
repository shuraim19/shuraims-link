# Release checklist

- [ ] Review the complete source, all retained vendor files, licenses and archive provenance.
- [ ] Verify the fresh install and uninstall on a separate Ubuntu 24.04 GNOME 46 session.
- [ ] Test the new iOS package alongside the original, but never run both receivers at once.
- [ ] Test connect, disconnect, reconnect, suspend/resume and host service shutdown.
- [ ] Test touch, pinch, settings, quality and FPS caps; measure actual receiver FPS.
- [ ] Verify optional layout and login startup, and test that no old service conflicts occur.
- [ ] Review USB handshake/authentication and receiver behavior on malformed input.
- [ ] Inspect staged Git files for secrets, Apple SDKs, backups and unnecessary binaries.
- [ ] Verify release checksums and record actual tested device/OS versions.
- [ ] Add screenshots or demonstration video with private content removed.
- [ ] Commit and push to GitHub only after review; publish as alpha/pre-release.
