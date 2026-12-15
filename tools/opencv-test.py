#!/usr/bin/env python3
"""Check that OpenCV (as used by Howdy) can read the IR camera.
usage: python3 -I tools/opencv-test.py <video node> [out.png]
Run tools/ir-pipeline.sh first. Reports frame shape/mean and the IR emitter
LED state while the stream is open and after release.
"""
import sys, time
import cv2

dev = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else None
LED = '/sys/class/leds/t14s-ir-emitter/brightness'

def led():
    try:
        return open(LED).read().strip()
    except OSError as e:
        return f'? ({e.strerror})'

print('opencv', cv2.__version__, '| LED before:', led())
cap = cv2.VideoCapture(dev, cv2.CAP_V4L2)
if not cap.isOpened():
    sys.exit('open failed')
cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*'GREY'))
cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 600)
fcc = int(cap.get(cv2.CAP_PROP_FOURCC))
print('fourcc', fcc.to_bytes(4, 'little').decode(errors='replace'),
      'size', int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), 'x',
      int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT)))

frame, ok_n, t0 = None, 0, time.time()
for i in range(45):
    ok, f = cap.read()
    if ok:
        ok_n += 1
        frame = f
    if i == 20:
        print('LED while streaming:', led())
dt = time.time() - t0
cap.release()
time.sleep(0.5)
print(f'frames ok {ok_n}/45 in {dt:.1f}s ({ok_n / dt:.1f} fps)')
if frame is not None:
    print('last frame shape', frame.shape, 'dtype', frame.dtype,
          'mean', round(float(frame.mean()), 1), 'max', int(frame.max()))
    if out:
        cv2.imwrite(out, frame)
        print('saved', out)
print('LED after release:', led())
