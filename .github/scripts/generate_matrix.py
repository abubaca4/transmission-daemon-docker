import urllib.request, json, os

req = urllib.request.Request("https://api.github.com/repos/transmission/transmission/releases")
req.add_header("User-Agent", "GitHub-Actions")

token = os.environ.get("GITHUB_TOKEN")
if token:
    req.add_header("Authorization", f"Bearer {token}")

try:
    with urllib.request.urlopen(req) as response:
        releases = json.loads(response.read().decode())
except Exception as e:
    print(f"Error fetching releases: {e}")
    releases = []

def get_commit_sha(ref):
    sha_req = urllib.request.Request(f"https://api.github.com/repos/transmission/transmission/commits/{ref}")
    sha_req.add_header("User-Agent", "GitHub-Actions")
    if token:
        sha_req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(sha_req) as response:
            return json.loads(response.read().decode())["sha"]
    except Exception as e:
        print(f"Error fetching SHA for {ref}: {e}")
        return ref

stable = next((r for r in releases if not r.get("prerelease")), None)
latest = releases[0] if releases else None

builds_by_sha = {}
def add_build(ref, tag):
    sha = get_commit_sha(ref)
    if sha not in builds_by_sha:
        builds_by_sha[sha] = {"ref": ref, "tags": []}
    if tag not in builds_by_sha[sha]["tags"]:
        builds_by_sha[sha]["tags"].append(tag)

add_build("main", "main")

if stable:
    add_build(stable["tag_name"], stable["tag_name"])
    add_build(stable["tag_name"], "latest")

if latest:
    add_build(latest["tag_name"], latest["tag_name"])
    add_build(latest["tag_name"], "latest-include-beta")

matrix = list(builds_by_sha.values())

with open(os.environ["GITHUB_OUTPUT"], "a") as f:
    f.write(f"matrix={json.dumps(matrix)}\n")
