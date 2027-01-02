"""A cloud session can read a job's notes but not its files: prints one PNG as notes.

    python3 qa/readme_shots/notes.py <dir> <number of the picture> <part 0..3>     # in the workflow
    python3 qa/readme_shots/notes.py --fetch <commit sha> <out dir>                # puts them together
Ten notes a step at 4,000 characters each.
"""
import base64, collections, glob, json, os, subprocess, sys

if sys.argv[1] == "--fetch":
    sha, out = sys.argv[2:4]
    api = lambda p: json.loads(subprocess.check_output(["gh", "api", "repos/gjawhar/wingman/" + p]))
    os.makedirs(out, exist_ok=True)
    got = collections.defaultdict(dict)
    for r in api("commits/%s/check-runs?per_page=100" % sha)["check_runs"]:
        if not r["name"].startswith("Picture "):
            continue
        for n in api("check-runs/%d/annotations?per_page=100" % r["id"]):
            t = (n.get("title") or "").split(" ")
            if t[0] == "png":
                got[t[1]][tuple(map(int, t[2].split("/")))] = n["message"]
    for name, parts in sorted(got.items()):
        total = next(iter(parts))[1]
        if len(parts) != total:
            print("%s: %d of %d parts" % (name, len(parts), total))
            continue
        open(os.path.join(out, name + ".png"), "wb").write(base64.b64decode("".join(parts[k] for k in sorted(parts))))
        print(name)
else:
    shots = sorted(glob.glob(os.path.join(sys.argv[1], "*", "*.png")))
    i, part = int(sys.argv[2]), int(sys.argv[3])
    if i < len(shots):
        from PIL import Image
        import io
        buf = io.BytesIO()
        Image.open(shots[i]).convert("RGB").save(buf, "PNG", optimize=True)
        data = base64.b64encode(buf.getvalue()).decode()
        chunks = [data[k:k + 4000] for k in range(0, len(data), 4000)]
        for k in range(part * 10, min(len(chunks), part * 10 + 10)):
            print("::notice title=png %s %d/%d::%s" % (os.path.basename(shots[i])[:-4], k + 1, len(chunks), chunks[k]))
        if len(chunks) > 40 and part == 3:
            print("::error::%s needs %d notes" % (shots[i], len(chunks)))
