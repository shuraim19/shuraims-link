# Build Guide

## 1. Build the ARMv7 iOS Receiver (`.deb`)

Requires Theos (`~/theos`), an ARMv7-capable LLVM/ld64 toolchain, and a compatible iOS SDK installed locally in `$THEOS/sdks/`.

```bash
cd ios
export THEOS="$HOME/theos"
make clean
make -j4 package FINALPACKAGE=1
cp packages/com.shuraim.link_0.5.1_iphoneos-arm.deb ../dist/shuraims-link-v0.5.1-ios-armv7.deb
```

Inspect the package:
```bash
dpkg-deb -I dist/shuraims-link-v0.5.1-ios-armv7.deb
dpkg-deb -c dist/shuraims-link-v0.5.1-ios-armv7.deb
```

Deploy to a jailbroken iPad over USB (`inetcat 22`):
```bash
ssh -T -o 'ProxyCommand=inetcat 22' -o HostKeyAlias=ipad-usb root@localhost 'cat > /tmp/shuraims-link.deb' < dist/shuraims-link-v0.5.1-ios-armv7.deb
ssh -t -o 'ProxyCommand=inetcat 22' -o HostKeyAlias=ipad-usb root@localhost 'dpkg -i /tmp/shuraims-link.deb && su mobile -c uicache'
```

## 2. Build the Ubuntu Debian Host Package (`.deb`)

```bash
bash packaging/build-host-deb.sh
dpkg-deb -I dist/shuraims-link-host_0.5.1_all.deb
```
