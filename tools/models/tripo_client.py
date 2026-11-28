"""Minimal Tripo 3D API client (stdlib only) for the AI model pilot (issue #33).

Docs: https://developers.tripo3d.ai/en  (base URL https://openapi.tripo3d.ai/v3)
Key:  read from the TRIPO_API_KEY environment variable. Never pass it on the command line.

Usage:
    python3 tripo_client.py pilot <out_dir> <tank_reference.png>
    python3 tripo_client.py status <task_id>

The pilot makes two models and writes each task's JSON next to the downloads:
    tank:     image-to-model from a render of our current tank (style match), smart low-poly
    rifleman: text-to-model, smart low-poly, then auto rig (biped)
Failed or cancelled tasks are not charged (per the billing docs).
"""
import json
import mimetypes
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

BASE = "https://openapi.tripo3d.ai/v3"
MODEL = "v3.1-20260211"
RIG_MODEL = "v3.0-20260909"


def _key():
    k = os.environ.get("TRIPO_API_KEY")
    if not k:
        sys.exit("TRIPO_API_KEY is not set (add it in the project's cloud environment settings)")
    return k


def _request(method, path, body=None, headers=None):
    h = {"Authorization": f"Bearer {_key()}"}
    h.update(headers or {})
    data = None
    if isinstance(body, (dict, list)):
        data = json.dumps(body).encode()
        h["Content-Type"] = "application/json"
    elif isinstance(body, bytes):
        data = body
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            out = json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path} -> HTTP {e.code}: {e.read().decode(errors='replace')[:500]}")
    if out.get("code") != 0:
        sys.exit(f"{method} {path} -> {json.dumps(out)[:500]}")
    return out["data"]


def upload(path):
    """POST /v3/files (multipart, field 'file') -> file_token."""
    boundary = uuid.uuid4().hex
    ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
    with open(path, "rb") as f:
        payload = f.read()
    body = (
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{os.path.basename(path)}\"\r\n"
        f"Content-Type: {ctype}\r\n\r\n"
    ).encode() + payload + f"\r\n--{boundary}--\r\n".encode()
    data = _request("POST", "/files", body, {"Content-Type": f"multipart/form-data; boundary={boundary}"})
    return data.get("file_token") or data


def create(path, body):
    data = _request("POST", path, body)
    return data["task_id"]


def wait(task_id, timeout=900):
    t0 = time.time()
    while True:
        d = _request("GET", f"/tasks/{task_id}")
        st = d.get("status")
        if st == "success":
            return d
        if st in ("failed", "cancelled", "banned", "expired"):
            sys.exit(f"task {task_id} {st}: {d.get('error_code')} {d.get('error_message')}")
        if time.time() - t0 > timeout:
            sys.exit(f"task {task_id} still {st} after {timeout}s")
        time.sleep(5)


def download(url, dst):
    with urllib.request.urlopen(url, timeout=300) as r, open(dst, "wb") as f:
        f.write(r.read())
    return dst


def run(out_dir, name, path, body):
    os.makedirs(out_dir, exist_ok=True)
    tid = create(path, body)
    print(f"{name}: task {tid} created")
    d = wait(tid)
    with open(os.path.join(out_dir, f"{name}.task.json"), "w") as f:
        json.dump(d, f, indent=2)
    url = d["output"]["model_url"]
    ext = os.path.splitext(url.split("?")[0])[1] or ".glb"
    dst = download(url, os.path.join(out_dir, name + ext))
    print(f"{name}: {d.get('credits_consumed')} credits -> {dst}")
    return tid, d


LOW_POLY = {"model": MODEL, "smart_low_poly": True, "texture": True, "pbr": True, "texture_quality": "standard"}

RIFLEMAN_PROMPT = (
    "Low-poly stylized WW2 infantry rifleman, generic olive drab wool uniform, round steel helmet, "
    "canvas webbing and ammo pouches, holding a bolt-action rifle, boots, painted hand-made texture, "
    "game-ready, full body, standing A-pose, no flags, no insignia, no emblems, no text"
)
RIFLEMAN_NEGATIVE = "insignia, swastika, flag, emblem, logo, text, modern camouflage, body armor, base, pedestal"


def pilot(out_dir, tank_image):
    token = upload(tank_image)
    run(out_dir, "tank_ai", "/generation/image-to-model", dict(LOW_POLY, input=token, enable_image_autofix=True))
    tid, _ = run(out_dir, "rifleman_ai", "/generation/text-to-model",
                 dict(LOW_POLY, prompt=RIFLEMAN_PROMPT, negative_prompt=RIFLEMAN_NEGATIVE))
    run(out_dir, "rifleman_ai_rigged", "/animations/rig",
        {"input": tid, "model": RIG_MODEL, "rig_type": "biped", "spec": "tripo", "out_format": "fbx"})


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "pilot" and len(sys.argv) == 4:
        pilot(sys.argv[2], sys.argv[3])
    elif cmd == "status" and len(sys.argv) == 3:
        print(json.dumps(_request("GET", f"/tasks/{sys.argv[2]}"), indent=2))
    else:
        sys.exit(__doc__)
