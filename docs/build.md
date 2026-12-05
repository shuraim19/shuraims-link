# Build the receiver

Requires a compatible Theos installation, ARMv7-capable toolchain, and a legally obtained iPhoneOS 6.1 SDK installed locally in Theos. Do not redistribute Apple SDKs. The vendored ARMv7 libjpeg-turbo archive and its notices are retained; verify their provenance before release.

```bash
cd ios
export THEOS="$HOME/theos"
make clean
make package FINALPACKAGE=1
```

`make package` does not install on an iPad. Inspect the result using `dpkg-deb -I` and `dpkg-deb -c`. The build is intended for legacy rootful jailbreaks; modern rootless devices are not supported or tested. Test the new package separately from the original receiver and do not run both at once.
