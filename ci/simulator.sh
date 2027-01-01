#!/bin/bash
# Runs the app on an iPhone simulator: the calls the site makes, opening without a network, and screenshots.
set -uxo pipefail
APP="$1"; PREVIEW="$2"; mkdir -p screens; OUT="$PWD/screens"
UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
c=[x for r,l in d.items() if 'iOS' in r for x in l if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']]
print(sorted(c,key=lambda x:x['name'])[-1]['udid'])")
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
shot() { xcrun simctl io "$UDID" screenshot "$OUT/$1.png" >/dev/null; }
open_app() { xcrun simctl terminate "$UDID" app.mudawen 2>/dev/null; xcrun simctl launch "$UDID" app.mudawen "$@"; }

python3 ../ci/server.py "$OUT" & SRV=$!
sleep 1
open_app -openURL http://localhost:8099/test
for _ in $(seq 40); do grep -q '"done"\|CRASH' "$OUT/log.jsonl" 2>/dev/null && break; sleep 2; done
shot 1-calls
kill $SRV; wait $SRV 2>/dev/null
open_app -openURL http://localhost:8099/test     # the server is gone now
sleep 12; shot 2-calls-offline

# The site itself (read only: nobody signs in), then the same with its address unreachable
open_app -openURL "$PREVIEW"; sleep 2; shot 3-splash
sleep 25; shot 4-site
open_app -openURL "$PREVIEW"; sleep 15
HOST=$(echo "$PREVIEW" | sed -E 's#https?://([^/]+).*#\1#')
xcrun simctl terminate "$UDID" app.mudawen
echo "127.0.0.1 $HOST" | sudo tee -a /etc/hosts; echo "::1 $HOST" | sudo tee -a /etc/hosts
sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder; sleep 2
curl -sS -m 5 "$PREVIEW" -o /dev/null && echo "STILL REACHABLE"
xcrun simctl launch "$UDID" app.mudawen -openURL "$PREVIEW"; sleep 15; shot 5-site-offline
cat "$OUT/log.jsonl" "$OUT/uploads.jsonl"

python3 - "$OUT" <<'PY'
import json, sys
out = sys.argv[1]
v = {}
for l in open(out + '/log.jsonl'):
    d = json.loads(l); v[d['name']] = d['value']
ups = [json.loads(l) for l in open(out + '/uploads.jsonl')]
want = {
    'serviceWorker': True, 'registered': True, 'badHost': 'ERR host_not_allowed', 'badId': 'ERR bad_input',
    'expired': 'ERR unauthorized', 'renewed': {'state': 'done'}, 'again': {'state': 'done'}, 'missing': {'state': 'missing'},
    'updated': 'd9', 'filesLeft': ['keep1'], 'appleHere': 'ERR sign_in_unsupported', 'done': 1, 'photoSize': [1536, 2048],
}
bad = {k: v.get(k) for k, w in want.items() if v.get(k) != w}
if [(u['id'], u['ok']) for u in ups] != [('a1', False), ('a1', True), ('b1', True)] or not all(u['jpeg'] and u['type'] == 'image/jpeg' for u in ups):
    bad['uploads'] = ups
if v.get('uploadedEvents') != 2: bad['uploadedEvents'] = v.get('uploadedEvents')
print('FAILED', bad) if bad else print('ALL CALLS OK')
sys.exit(bool(bad))
PY
