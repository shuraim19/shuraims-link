#!/usr/bin/python3
import dbus, gi, socket, struct, subprocess, secrets, threading, time, signal
from dbus.mainloop.glib import DBusGMainLoop
gi.require_version('Gst','1.0')
from gi.repository import Gst, GLib
# LINK configurable streaming
import argparse

parser = argparse.ArgumentParser(
    description="Shuraim's LINK - USB display engine"
)
parser.add_argument("--quality", type=int, default=60)
parser.add_argument("--fps", type=int, default=0,
                    help="Frame rate limit; 0 uses native capture")
args = parser.parse_args()

if not 1 <= args.quality <= 100:
    parser.error("Quality must be between 1 and 100")

if not 0 <= args.fps <= 60:
    parser.error("FPS must be between 0 and 60")

W,H=1024,768
FPS=args.fps
QUALITY=args.quality
RATE=(f"videorate drop-only=true max-rate={FPS} ! "
      if FPS else "")

frame_count=0
stats_start=time.monotonic()

Gst.init(None)
DBusGMainLoop(set_as_default=True)
loop=GLib.MainLoop()
rd=sc=stream=pipeline=sock=proxy=None
stream_path=None
active_slots=set()
ready=False

def control(msg):
    data=msg.encode()
    sock.sendall(struct.pack('>I',len(data)|0x80000000)+data)

def release():
    for slot in list(active_slots):
        try: rd.NotifyTouchUp(dbus.UInt32(slot))
        except dbus.DBusException: pass
    active_slots.clear()

def touch(line):
    if not ready or not rd: return False
    try:
        kind,slot,x,y=line[3:].split(',')
        slot,x,y=int(slot),int(x),int(y)
        if kind not in ('down','move','up') or not (0<=slot<10 and 0<=x<=10000 and 0<=y<=10000): return False
        pos=(str(stream_path),dbus.UInt32(slot),dbus.Double(x*(W-1)/10000),dbus.Double(y*(H-1)/10000))
        if kind=='down':
            if slot in active_slots: rd.NotifyTouchUp(dbus.UInt32(slot)); active_slots.discard(slot)
            rd.NotifyTouchDown(*pos); active_slots.add(slot)
        elif kind=='move' and slot in active_slots:
            rd.NotifyTouchMotion(*pos)
        elif kind=='up' and slot in active_slots:
            rd.NotifyTouchUp(dbus.UInt32(slot)); active_slots.discard(slot)
    except (ValueError,dbus.DBusException) as e:
        print('Input:',e,flush=True)
        release()
    return False

def receive():
    buf=b''
    try:
        while True:
            try: data=sock.recv(8192)
            except socket.timeout: continue
            if not data: break
            buf+=data
            while b'\n' in buf:
                raw,buf=buf.split(b'\n',1)
                line=raw.decode(errors='replace').strip()
                if line.startswith('mt='): GLib.idle_add(touch,line)
            if len(buf)>65536: break
    except (OSError,ValueError): pass
    finally: GLib.idle_add(stop)

def stop(*args):
    loop.quit()
    return False

def ping():
    try: control('ping'); return True
    except OSError: return stop()

def frames(sink):
    global ready, frame_count, stats_start
    try:
        sample=sink.emit('try-pull-sample',0)
        if sample:
            b=sample.get_buffer(); data=b.extract_dup(0,b.get_size())
            sock.sendall(struct.pack('>I',len(data))+data)
            frame_count += 1
            elapsed = time.monotonic() - stats_start
            if elapsed >= 5:
                print(f'LINK stream: {frame_count/elapsed:.1f} FPS',
                      flush=True)
                frame_count = 0
                stats_start = time.monotonic()
            if not ready:
                ready=True
                print('Streaming. Test native touch and pinch on the iPad.',flush=True)
        return True
    except OSError as e:
        print('USB:',e,flush=True); return stop()

def start_capture(node):
    global pipeline
    try:
        pipeline=Gst.parse_launch(f'pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! video/x-raw,format=BGRx,width={W},height={H} ! queue max-size-buffers=1 leaky=downstream ! {RATE}videoconvert ! jpegenc quality={QUALITY} ! appsink name=frames sync=false max-buffers=1 drop=true')
        gstbus=pipeline.get_bus(); gstbus.add_signal_watch()
        def error(bus,msg):
            print('Capture error:',msg.parse_error(),flush=True); stop()
        gstbus.connect('message::error',error)
        pipeline.set_state(Gst.State.PLAYING)
        GLib.timeout_add(5,frames,pipeline.get_by_name('frames'))
    except Exception as e:
        print('Capture:',e,flush=True); stop()

try:
    proxy=subprocess.Popen(['iproxy','18766','8766'])
    time.sleep(1)
    if proxy.poll() is not None: raise RuntimeError('iproxy could not start')
    sock=socket.create_connection(('127.0.0.1',18766),timeout=10)
    sock.sendall(b'IPSCRN03'+struct.pack('>II',W,H)); control('mode=usb')
    reader=sock.makefile('rb',buffering=0)
    deadline=time.monotonic()+15
    while True:
        if time.monotonic()>deadline: raise RuntimeError('Handshake timed out')
        line=reader.readline(4096)
        if len(line)>=4096: raise RuntimeError('Oversized handshake')
        if not line: raise RuntimeError('iPadScreen not responding; open the app')
        if line.startswith(b'hello'):
            if b' pair' in line: control('key='+secrets.token_hex(32))
            break
    sock.settimeout(8)
    bus=dbus.SessionBus()
    r='org.gnome.Mutter.RemoteDesktop'; s='org.gnome.Mutter.ScreenCast'
    rm=dbus.Interface(bus.get_object(r,'/org/gnome/Mutter/RemoteDesktop'),r)
    if not int(dbus.Interface(bus.get_object(r,'/org/gnome/Mutter/RemoteDesktop'),'org.freedesktop.DBus.Properties').Get(r,'SupportedDeviceTypes')) & 4:
        raise RuntimeError('This GNOME session does not expose touchscreen input')
    rp=rm.CreateSession(); robj=bus.get_object(r,rp)
    rd=dbus.Interface(robj,r+'.Session')
    sid=dbus.Interface(robj,'org.freedesktop.DBus.Properties').Get(r+'.Session','SessionId')
    sm=dbus.Interface(bus.get_object(s,'/org/gnome/Mutter/ScreenCast'),s)
    sp=sm.CreateSession(dbus.Dictionary({'remote-desktop-session-id':dbus.String(sid)},signature='sv'))
    sc=dbus.Interface(bus.get_object(s,sp),s+'.Session')
    stream_path=sc.RecordVirtual(dbus.Dictionary({'is-platform':dbus.Boolean(True),'cursor-mode':dbus.UInt32(1)},signature='sv'))
    stream=dbus.Interface(bus.get_object(s,stream_path),s+'.Stream')
    stream.connect_to_signal('PipeWireStreamAdded',start_capture)
    rd.connect_to_signal('Closed',stop)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT,signal.SIGTERM,stop)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT,signal.SIGINT,stop)
    rd.Start()
    threading.Thread(target=receive,daemon=True).start()
    GLib.timeout_add_seconds(2,ping)
    loop.run()
except Exception as e:
    print('Display stopped:',e,flush=True)
finally:
    ready=False; release()
    if pipeline: pipeline.set_state(Gst.State.NULL)
    if rd:
        try: rd.Stop()
        except dbus.DBusException: pass
    if sock:
        try: sock.shutdown(socket.SHUT_RDWR)
        except OSError: pass
        sock.close()
    if proxy and proxy.poll() is None:
        proxy.terminate(); proxy.wait()
