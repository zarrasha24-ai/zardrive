#!/bin/bash
# plays a drive at 40 km/h (one GPS reading a second, a right turn after 300 m, a stop at the end) into the emulator and records the app
set -x
adb install -r -g apps/driver/build/app/outputs/flutter-apk/app-profile.apk
adb shell settings put secure location_mode 3
adb emu geo fix 71.5 34.0 300 10 0; adb logcat -c
P=com.zarrasha.rider.beta
adb shell am start -n $P/$(cat /tmp/act); 
python3 - <<'PY'
import subprocess, time, math, random
random.seed(1); cx=111320*math.cos(math.radians(34)); t0=time.time(); v=11.1; n=0
while time.time()-t0<118:
    t=time.time()-t0; d=0 if t<14 else min((t-14)*v, 1100); sp=v if 0<d<1100 else 0
    y,x=(d,0) if d<300 else (300,d-300)
    y+=random.uniform(-4,4); x+=random.uniform(-4,4)
    subprocess.run(['adb','emu','geo','fix',f'{71.5+x/cx:.7f}',f'{34+y/111320:.7f}','300','10',f'{sp*1.944:.2f}'],stdout=subprocess.DEVNULL)
    n+=1
    if n in (30,50,75): subprocess.run(f'adb exec-out screencap -p > /tmp/s{n}.png',shell=True)
    time.sleep(max(0,1-((time.time()-t0)%1)))
PY
sleep 22
adb logcat -d > /tmp/log.txt; adb shell dumpsys location | grep -iA3 "$P" | head -20
grep -E "ZR(ON|OFF|FRAMES)|FATAL|AndroidRuntime|E/flutter" /tmp/log.txt | head -40
grep -E 'ANR in|Authorization|Input dispatching|Google Maps|Google Android|MapsInit|Maps SDK|m140|DynamiteModule|EGL|FATAL' /tmp/log.txt | sed -E 's/^.{31}//' | sort | uniq -c | sort -rn | cut -c1-240 | head; adb shell dumpsys gfxinfo com.zarrasha.rider.beta | grep -E 'Total frames|Janky|percentile' | head -8
python3 check/read.py || true

python3 -m pip install -q pillow; python3 - <<'PY2'
import base64,io,glob
from PIL import Image
for f in sorted(glob.glob('/tmp/s*.png')):
    try:
        i=Image.open(f).convert('RGB'); i.thumbnail((300,650)); b=io.BytesIO(); i.save(b,'JPEG',quality=55); print('PIC',f[5:],base64.b64encode(b.getvalue()).decode())
    except Exception as e: print('no pic',f,e)
PY2
