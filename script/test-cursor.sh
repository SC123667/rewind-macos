#!/bin/bash
# Requires an active macOS desktop and a built app. No editor or account required.
set -euo pipefail
source "$(dirname "$0")/../env.sh"
sandbox="$(mktemp -d "$REWIND_WORK_DIR/cursor-XXXXXXXX")"
app="$sandbox/Rewind.app"
ditto dist/Rewind.app "$app"
trap 'rm -rf "$sandbox"' EXIT
export REWIND_HOME="$sandbox/data"
python3 -B - "$sandbox" <<'PY'
import hashlib, json, sqlite3, os, pathlib, subprocess, sys, time
sandbox=pathlib.Path(sys.argv[1])
app=sandbox/'Rewind.app'
vault=sandbox/'data'
project=sandbox/'Test project'
vault.mkdir()
project.mkdir()
source=project/'Main.swift'
source.write_text('let value = 1')
index=vault/(hashlib.sha256(str(project).encode()).hexdigest()+'.json')
(vault/'active.json').write_text(json.dumps(str(project)))
frame=dict(id='fixture',date=0,title='Start',files={},touched=[],skipped=0,kind='fixture')
index.write_text(json.dumps(dict(root=str(project),tracking='关闭',cursorEnabled=True,frames=[frame])))
# Launch just this fixture as a child so headless tests inherit the
# caller's volume access and can always reap the exact process.
import atexit
proc=subprocess.Popen([str(app/'Contents/MacOS/Rewind'),'--background-test'])
def finish():
    if proc.poll() is None:
        proc.terminate()
        try: proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
atexit.register(finish)
for _ in range(300):
    if (vault/'Bridge/cursor-active').exists():break
    time.sleep(.1)
else:raise RuntimeError('Cursor listener did not start')
assert not (vault/'Bridge/active').exists()
def send(name,**kwargs):
    body=dict(hook_event_name=name,conversation_id='c',generation_id='g',cursor_version='2.0',
              workspace_roots=[str(project)],model='gpt-5',user_email='ignored@example.invalid',
              attachments=[{'file_path':'ignored.txt'}])
    body.update(kwargs)
    result=subprocess.run([str(app/'Contents/MacOS/Rewind'),'--cursor-hook'],text=True,
                          input=json.dumps(body),capture_output=True,check=True,timeout=10)
    assert json.loads(result.stdout)==({'continue':True} if name=='beforeSubmitPrompt' else {})
def turns():
    files={}
    result=[]
    with sqlite3.connect(index.with_suffix('.sqlite')) as db:
        for meta,delta in db.execute("SELECT meta,delta FROM frames ORDER BY seq"):
            frame=json.loads(meta)
            patch=json.loads(delta)
            files.update(patch['put'])
            for key in patch['drop']: files.pop(key,None)
            frame['files']=files.copy()
            if 'turn' in frame: result.append(frame)
    return result
send('beforeSubmitPrompt',model='claude-sonnet',prompt='must not appear')
assert turns()==[]
send('beforeSubmitPrompt',prompt='Update demo')
assert len(turns())==1 and turns()[0]['turn']['state']=='记录中'
source.write_text('let value = 2')
send('stop',status='completed')
a,b=turns()
assert b['turn']['state']=='已结束' and b['kind']=='Cursor' and b['turn']['prompt']=='Update demo'
assert b['startID']==a['id'] and b['touched']==['Main.swift']
assert all(s not in json.dumps(turns()) for s in ['ignored.txt','ignored@example.invalid','must not appear'])
for f,i in [(a,1),(b,2)]:
    key=f['files']['Main.swift']
    assert (vault/'Objects'/key[:2]/key).read_text()=='let value = '+str(i)
send('stop',status='completed')
assert len(turns())==2
send('beforeSubmitPrompt',generation_id='new',prompt='Another task')
send('sessionEnd',generation_id='')
assert turns()[-1]['turn']['state']=='监听中断'
print('PASS packaged Cursor hook replay: isolated GUI, opt-out, source filter, start/stop, idempotency, session end')
PY
